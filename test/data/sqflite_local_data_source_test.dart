import 'dart:ffi';
import 'dart:io';

import 'package:contacts_manager/features/contacts/data/datasources/sqflite_contacts_local_data_source.dart';
import 'package:contacts_manager/features/contacts/data/local/local_write.dart';
import 'package:contacts_manager/features/contacts/data/local/pending_operation.dart';
import 'package:contacts_manager/features/contacts/data/local/stored_contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_results.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/builders.dart';

/// These tests run the real SQL against an in-memory SQLite. They need the
/// native sqlite3 library, which ships with macOS/Linux; when it cannot be
/// found the tests are reported as skipped rather than failing.
String? _skipReason() {
  final candidates = Platform.isWindows
      ? ['sqlite3.dll']
      : Platform.isMacOS
          ? ['libsqlite3.dylib']
          : ['libsqlite3.so', 'libsqlite3.so.0'];
  for (final name in candidates) {
    try {
      DynamicLibrary.open(name);
      return null;
    } catch (_) {
      continue;
    }
  }
  return 'native sqlite3 library not found';
}

void main() {
  final skip = _skipReason();
  late SqfliteContactsLocalDataSource store;

  setUp(() async {
    if (skip != null) return;
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: SqfliteContactsLocalDataSource.schemaVersion,
        onCreate: SqfliteContactsLocalDataSource.createSchema,
      ),
    );
    addTearDown(db.close);
    store = SqfliteContactsLocalDataSource(db);
  });

  test('round-trips contacts in sort order and hides tombstones', () async {
    await store.apply(
      LocalWrite(
        upserts: [
          stored(serverContact(2, name: 'Bea')),
          stored(serverContact(1, name: 'Ann')),
          stored(serverContact(3, name: 'Cy'), deleted: true),
        ],
      ),
    );

    final snapshot = await store.queryContacts(query: '', limit: 10);
    expect(snapshot.items.map((c) => c.name), ['Ann', 'Bea']);
    expect(snapshot.total, 2);
    expect((await store.getStored('r3'))!.deleted, isTrue);
  }, skip: skip);

  test('limit windows the rows but total counts every match', () async {
    await store.apply(
      LocalWrite(upserts: [for (var i = 1; i <= 5; i++) stored(serverContact(i))]),
    );
    final snapshot = await store.queryContacts(query: '', limit: 2);
    expect(snapshot.items, hasLength(2));
    expect(snapshot.total, 5);
  }, skip: skip);

  test('search is case-insensitive, matches email and escapes wildcards',
      () async {
    await store.apply(
      LocalWrite(
        upserts: [
          stored(serverContact(1, name: 'Émile Zola', email: 'e@x.org')),
          stored(serverContact(2, name: '100% Real', email: 'r@x.org')),
          stored(serverContact(3, name: 'Other', email: 'o@x.org')),
        ],
      ),
    );
    Future<List<String>> ids(String q) async =>
        (await store.queryContacts(query: q, limit: 10))
            .items
            .map((c) => c.id)
            .toList();

    expect(await ids('ÉMILE'), ['r1']);
    expect(await ids('r@x'), ['r2']);
    expect(await ids('%'), ['r2']);
    expect(await ids('_'), isEmpty);
  }, skip: skip);

  test('remote import skips pending, tombstoned, edited and forgotten rows',
      () async {
    await store.apply(
      LocalWrite(
        upserts: [
          stored(serverContact(1, name: 'Pending', status: SyncStatus.pending)),
          stored(serverContact(2, name: 'Edited'), locallyEdited: true),
          stored(serverContact(3, name: 'Plain')),
        ],
        rememberDeletedRemoteIds: [4],
      ),
    );

    await store.upsertRemoteContacts(
      [
        for (var i = 1; i <= 5; i++)
          stored(serverContact(i, name: 'Server $i')),
      ],
      preserveLocalEdits: true,
    );

    final names = {
      for (final c in (await store.queryContacts(query: '', limit: 10)).items)
        c.id: c.name,
    };
    expect(names['r1'], 'Pending');
    expect(names['r2'], 'Edited');
    expect(names['r3'], 'Server 3');
    expect(names.containsKey('r4'), isFalse);
    expect(names['r5'], 'Server 5');
  }, skip: skip);

  test('queue lifecycle: add, update, count, reset in-flight, remove',
      () async {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    await store.apply(
      LocalWrite(
        addOperations: [
          NewOperation(
            contactId: 'a',
            type: OperationType.create,
            createdAt: now,
          ),
          NewOperation(
            contactId: 'a',
            type: OperationType.update,
            createdAt: now,
          ),
        ],
      ),
    );
    var queue = await store.readQueue();
    expect(queue.map((o) => o.type), [
      OperationType.create,
      OperationType.update,
    ]);

    await store.apply(
      LocalWrite(
        updateOperations: [
          queue.first.copyWith(
            inFlight: true,
            status: OperationStatus.failed,
            attempts: 3,
            lastError: 'boom',
          ),
        ],
      ),
    );
    final counts = await store.operationCounts();
    expect(counts.pending, 1);
    expect(counts.failed, 1);

    await store.resetInFlight();
    final first = (await store.getOperation(queue.first.id))!;
    expect(first.inFlight, isFalse);
    expect(first.attempts, 3);
    expect(first.lastError, 'boom');

    await store.apply(LocalWrite(removeOperationIds: [queue.first.id]));
    queue = await store.operationsFor('a');
    expect(queue, hasLength(1));
  }, skip: skip);

  test('list cursor persists', () async {
    expect((await store.readListMeta()).nextSkip, 0);
    await store.writeListMeta(const ListMeta(nextSkip: 40, total: 208));
    final meta = await store.readListMeta();
    expect(meta.nextSkip, 40);
    expect(meta.total, 208);
    expect(meta.hasMore, isTrue);
  }, skip: skip);

  test('emits a change event after each committed write', () async {
    final events = <void>[];
    final sub = store.changes.listen(events.add);
    await store.apply(LocalWrite(upserts: [stored(serverContact(1))]));
    await pumpEventQueue();
    await sub.cancel();
    expect(events, hasLength(1));
  }, skip: skip);

  test('sorts by name and by city (blank cities last), case-insensitively',
      () async {
    Contact withCity(int id, String name, String? city) =>
        serverContact(id, name: name).copyWith(city: city);
    await store.apply(
      LocalWrite(
        upserts: [
          stored(withCity(1, 'bob', 'Zurich')),
          stored(withCity(2, 'Amy', null)),
          stored(withCity(3, 'Cy', 'amsterdam')),
        ],
      ),
    );
    Future<List<String>> order(ContactSort sort) async =>
        (await store.queryContacts(query: '', limit: 10, sort: sort))
            .items
            .map((c) => c.name)
            .toList();

    expect(await order(ContactSort.defaultOrder), ['bob', 'Amy', 'Cy']);
    expect(await order(ContactSort.name), ['Amy', 'bob', 'Cy']);
    expect(await order(ContactSort.city), ['Cy', 'bob', 'Amy']);
  }, skip: skip);
}
