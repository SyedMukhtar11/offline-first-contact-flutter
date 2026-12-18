import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../../core/utils/async_lock.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_results.dart';
import '../local/local_write.dart';
import '../local/pending_operation.dart';
import '../local/stored_contact.dart';
import 'contacts_local_data_source.dart';

/// sqflite implementation. Three tables:
///
/// * `contacts`  - the source of truth the UI reads from
/// * `pending_ops` - the outbound sync queue (outbox)
/// * `meta` / `deleted_remote_ids` - pagination cursor and delete memory
class SqfliteContactsLocalDataSource implements ContactsLocalDataSource {
  SqfliteContactsLocalDataSource(this._db);

  final Database _db;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final AsyncLock _lock = AsyncLock();

  static const int schemaVersion = 1;
  static const String _fileName = 'contacts_manager.db';
  static const String _nextSkipKey = 'list_next_skip';
  static const String _totalKey = 'list_total';

  /// Opens (creating if needed) the on-disk database.
  static Future<Database> open({String? path}) async {
    final resolved = path ?? p.join(await getDatabasesPath(), _fileName);
    return openDatabase(
      resolved,
      version: schemaVersion,
      onCreate: createSchema,
    );
  }

  /// Public so tests can build the same schema on an in-memory database.
  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE contacts (
        id TEXT PRIMARY KEY,
        remote_id INTEGER,
        name TEXT NOT NULL,
        email TEXT NOT NULL,
        phone TEXT NOT NULL,
        avatar_url TEXT,
        city TEXT,
        company TEXT,
        sync_status TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        locally_edited INTEGER NOT NULL DEFAULT 0,
        sort_key INTEGER NOT NULL,
        search_key TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_contacts_visible ON contacts (deleted, sort_key)',
    );
    await db.execute('''
      CREATE TABLE pending_ops (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        contact_id TEXT NOT NULL,
        type TEXT NOT NULL,
        status TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        in_flight INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_pending_ops_contact ON pending_ops (contact_id)',
    );
    await db.execute(
      'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE deleted_remote_ids (remote_id INTEGER PRIMARY KEY)',
    );
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<T> runExclusive<T>(Future<T> Function() action) =>
      _lock.synchronized(action);

  // --------------------------------------------------------------- contacts

  @override
  Future<ContactsSnapshot> queryContacts({
    required String query,
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  }) async {
    final needle = query.trim().toLowerCase();
    final where = StringBuffer('deleted = 0');
    final args = <Object?>[];
    if (needle.isNotEmpty) {
      where.write(r" AND search_key LIKE ? ESCAPE '\'");
      args.add('%${_escapeLike(needle)}%');
    }
    final rows = await _db.query(
      'contacts',
      where: where.toString(),
      whereArgs: args,
      orderBy: _orderBy(sort),
      limit: limit,
    );
    final countRows = await _db.rawQuery(
      'SELECT COUNT(*) FROM contacts WHERE $where',
      args,
    );
    return ContactsSnapshot(
      items: rows.map((row) => _storedFromRow(row).contact).toList(),
      total: Sqflite.firstIntValue(countRows) ?? 0,
    );
  }

  static String _orderBy(ContactSort sort) {
    switch (sort) {
      case ContactSort.defaultOrder:
        return 'sort_key ASC, id ASC';
      case ContactSort.name:
        return 'name COLLATE NOCASE ASC, id ASC';
      case ContactSort.city:
        // Contacts without a city go last.
        return "(city IS NULL OR city = '') ASC, city COLLATE NOCASE ASC, "
            'name COLLATE NOCASE ASC, id ASC';
    }
  }

  @override
  Future<StoredContact?> getStored(String id) async {
    final rows = await _db.query(
      'contacts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _storedFromRow(rows.first);
  }

  @override
  Future<void> upsertRemoteContacts(
    List<StoredContact> remote, {
    required bool preserveLocalEdits,
  }) async {
    if (remote.isEmpty) return;
    var changed = false;
    await _db.transaction((txn) async {
      for (final incoming in remote) {
        final id = incoming.contact.id;
        final existing = await txn.query(
          'contacts',
          columns: ['sync_status', 'deleted', 'locally_edited'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final row = existing.first;
          final protected = row['deleted'] == 1 ||
              row['sync_status'] != SyncStatus.synced.name ||
              (preserveLocalEdits && row['locally_edited'] == 1);
          if (protected) continue;
        } else {
          final remoteId = incoming.contact.remoteId;
          if (remoteId != null) {
            final tombstone = await txn.query(
              'deleted_remote_ids',
              where: 'remote_id = ?',
              whereArgs: [remoteId],
              limit: 1,
            );
            if (tombstone.isNotEmpty) continue;
          }
        }
        await txn.insert(
          'contacts',
          _rowFromStored(incoming),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        changed = true;
      }
    });
    if (changed) _notify();
  }

  @override
  Future<void> apply(LocalWrite write) async {
    if (write.isEmpty) return;
    await _db.transaction((txn) async {
      for (final id in write.removeOperationIds) {
        await txn.delete('pending_ops', where: 'id = ?', whereArgs: [id]);
      }
      for (final id in write.hardDeleteContactIds) {
        await txn.delete('contacts', where: 'id = ?', whereArgs: [id]);
      }
      for (final stored in write.upserts) {
        await txn.insert(
          'contacts',
          _rowFromStored(stored),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final operation in write.addOperations) {
        await txn.insert('pending_ops', <String, Object?>{
          'contact_id': operation.contactId,
          'type': operation.type.name,
          'status': OperationStatus.pending.name,
          'attempts': 0,
          'next_attempt_at': 0,
          'in_flight': 0,
          'created_at': operation.createdAt.millisecondsSinceEpoch,
        });
      }
      for (final operation in write.updateOperations) {
        await txn.update(
          'pending_ops',
          <String, Object?>{
            'status': operation.status.name,
            'attempts': operation.attempts,
            'next_attempt_at': operation.nextAttemptAt.millisecondsSinceEpoch,
            'last_error': operation.lastError,
            'in_flight': operation.inFlight ? 1 : 0,
          },
          where: 'id = ?',
          whereArgs: [operation.id],
        );
      }
      for (final remoteId in write.rememberDeletedRemoteIds) {
        await txn.insert(
          'deleted_remote_ids',
          <String, Object?>{'remote_id': remoteId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
    _notify();
  }

  // ----------------------------------------------------------------- queue

  @override
  Future<List<PendingOperation>> readQueue() async {
    final rows = await _db.query('pending_ops', orderBy: 'id ASC');
    return rows.map(_operationFromRow).toList();
  }

  @override
  Future<List<PendingOperation>> operationsFor(String contactId) async {
    final rows = await _db.query(
      'pending_ops',
      where: 'contact_id = ?',
      whereArgs: [contactId],
      orderBy: 'id ASC',
    );
    return rows.map(_operationFromRow).toList();
  }

  @override
  Future<PendingOperation?> getOperation(int id) async {
    final rows = await _db.query(
      'pending_ops',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _operationFromRow(rows.first);
  }

  @override
  Future<OperationCounts> operationCounts() async {
    final rows = await _db.rawQuery(
      'SELECT status, COUNT(*) AS total FROM pending_ops GROUP BY status',
    );
    var pending = 0;
    var failed = 0;
    for (final row in rows) {
      final total = row['total'] as int? ?? 0;
      if (row['status'] == OperationStatus.failed.name) {
        failed = total;
      } else {
        pending = total;
      }
    }
    return OperationCounts(pending: pending, failed: failed);
  }

  @override
  Future<void> resetInFlight() async {
    final updated = await _db.update(
      'pending_ops',
      <String, Object?>{'in_flight': 0},
      where: 'in_flight = 1',
    );
    if (updated > 0) _notify();
  }

  // ------------------------------------------------------------------ meta

  @override
  Future<ListMeta> readListMeta() async {
    final nextSkip = int.tryParse(await _readMeta(_nextSkipKey) ?? '') ?? 0;
    final total = int.tryParse(await _readMeta(_totalKey) ?? '');
    return ListMeta(nextSkip: nextSkip, total: total);
  }

  @override
  Future<void> writeListMeta(ListMeta meta) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'meta',
        <String, Object?>{'key': _nextSkipKey, 'value': '${meta.nextSkip}'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final total = meta.total;
      if (total != null) {
        await txn.insert(
          'meta',
          <String, Object?>{'key': _totalKey, 'value': '$total'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<String?> _readMeta(String key) async {
    final rows = await _db.query(
      'meta',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  // --------------------------------------------------------------- mapping

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  static String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  static Map<String, Object?> _rowFromStored(StoredContact stored) {
    final contact = stored.contact;
    return <String, Object?>{
      'id': contact.id,
      'remote_id': contact.remoteId,
      'name': contact.name,
      'email': contact.email,
      'phone': contact.phone,
      'avatar_url': contact.avatarUrl,
      'city': contact.city,
      'company': contact.company,
      'sync_status': contact.syncStatus.name,
      'deleted': stored.deleted ? 1 : 0,
      'locally_edited': stored.locallyEdited ? 1 : 0,
      'sort_key': contact.sortKey,
      'search_key': '${contact.name} ${contact.email}'.toLowerCase(),
    };
  }

  static StoredContact _storedFromRow(Map<String, Object?> row) {
    return StoredContact(
      contact: Contact(
        id: row['id']! as String,
        remoteId: row['remote_id'] as int?,
        name: row['name']! as String,
        email: row['email']! as String,
        phone: row['phone']! as String,
        avatarUrl: row['avatar_url'] as String?,
        city: row['city'] as String?,
        company: row['company'] as String?,
        syncStatus: SyncStatus.values.byName(row['sync_status']! as String),
        sortKey: row['sort_key']! as int,
      ),
      deleted: row['deleted'] == 1,
      locallyEdited: row['locally_edited'] == 1,
    );
  }

  static PendingOperation _operationFromRow(Map<String, Object?> row) {
    return PendingOperation(
      id: row['id']! as int,
      contactId: row['contact_id']! as String,
      type: OperationType.values.byName(row['type']! as String),
      status: OperationStatus.values.byName(row['status']! as String),
      attempts: row['attempts']! as int,
      nextAttemptAt: DateTime.fromMillisecondsSinceEpoch(
        row['next_attempt_at']! as int,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at']! as int,
      ),
      lastError: row['last_error'] as String?,
      inFlight: row['in_flight'] == 1,
    );
  }
}
