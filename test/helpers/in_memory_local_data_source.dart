import 'dart:async';

import 'package:contacts_manager/core/utils/async_lock.dart';
import 'package:contacts_manager/features/contacts/data/datasources/contacts_local_data_source.dart';
import 'package:contacts_manager/features/contacts/data/local/local_write.dart';
import 'package:contacts_manager/features/contacts/data/local/pending_operation.dart';
import 'package:contacts_manager/features/contacts/data/local/stored_contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_results.dart';

/// Map-backed implementation of the local data source with the same semantics
/// as the sqflite one. Lets repository/sync tests run instantly and exposes
/// its internals for assertions.
class InMemoryContactsLocalDataSource implements ContactsLocalDataSource {
  final Map<String, StoredContact> rows = <String, StoredContact>{};
  final Map<int, PendingOperation> operations = <int, PendingOperation>{};
  final Set<int> deletedRemoteIds = <int>{};
  ListMeta meta = const ListMeta();

  int _nextOperationId = 1;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final AsyncLock _lock = AsyncLock();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<T> runExclusive<T>(Future<T> Function() action) =>
      _lock.synchronized(action);

  @override
  Future<ContactsSnapshot> queryContacts({
    required String query,
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  }) async {
    final needle = query.trim().toLowerCase();
    final matches = rows.values.where((stored) {
      if (stored.deleted) return false;
      if (needle.isEmpty) return true;
      final contact = stored.contact;
      return '${contact.name} ${contact.email}'.toLowerCase().contains(needle);
    }).toList()
      ..sort((a, b) {
        int byKey() => a.contact.sortKey.compareTo(b.contact.sortKey);
        int byName() => a.contact.name
            .toLowerCase()
            .compareTo(b.contact.name.toLowerCase());
        final cityA = a.contact.city ?? '';
        final cityB = b.contact.city ?? '';
        final result = switch (sort) {
          ContactSort.defaultOrder => byKey(),
          ContactSort.name => byName(),
          ContactSort.city => cityA.isEmpty != cityB.isEmpty
              ? (cityA.isEmpty ? 1 : -1)
              : (cityA.toLowerCase().compareTo(cityB.toLowerCase()) != 0
                  ? cityA.toLowerCase().compareTo(cityB.toLowerCase())
                  : byName()),
        };
        return result != 0 ? result : a.contact.id.compareTo(b.contact.id);
      });
    return ContactsSnapshot(
      items: matches.take(limit).map((stored) => stored.contact).toList(),
      total: matches.length,
    );
  }

  @override
  Future<StoredContact?> getStored(String id) async => rows[id];

  @override
  Future<void> upsertRemoteContacts(
    List<StoredContact> remote, {
    required bool preserveLocalEdits,
  }) async {
    var changed = false;
    for (final incoming in remote) {
      final id = incoming.contact.id;
      final existing = rows[id];
      if (existing != null) {
        final protected = existing.deleted ||
            existing.contact.syncStatus.name != 'synced' ||
            (preserveLocalEdits && existing.locallyEdited);
        if (protected) continue;
      } else if (incoming.contact.remoteId != null &&
          deletedRemoteIds.contains(incoming.contact.remoteId)) {
        continue;
      }
      rows[id] = incoming;
      changed = true;
    }
    if (changed) _changes.add(null);
  }

  @override
  Future<void> apply(LocalWrite write) async {
    if (write.isEmpty) return;
    write.removeOperationIds.forEach(operations.remove);
    write.hardDeleteContactIds.forEach(rows.remove);
    for (final stored in write.upserts) {
      rows[stored.contact.id] = stored;
    }
    for (final added in write.addOperations) {
      final id = _nextOperationId++;
      operations[id] = PendingOperation(
        id: id,
        contactId: added.contactId,
        type: added.type,
        nextAttemptAt: DateTime.fromMillisecondsSinceEpoch(0),
        createdAt: added.createdAt,
      );
    }
    for (final updated in write.updateOperations) {
      if (operations.containsKey(updated.id)) operations[updated.id] = updated;
    }
    deletedRemoteIds.addAll(write.rememberDeletedRemoteIds);
    _changes.add(null);
  }

  @override
  Future<List<PendingOperation>> readQueue() async =>
      operations.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  @override
  Future<List<PendingOperation>> operationsFor(String contactId) async =>
      (await readQueue()).where((op) => op.contactId == contactId).toList();

  @override
  Future<PendingOperation?> getOperation(int id) async => operations[id];

  @override
  Future<OperationCounts> operationCounts() async {
    final all = operations.values;
    return OperationCounts(
      pending: all.where((o) => o.status == OperationStatus.pending).length,
      failed: all.where((o) => o.status == OperationStatus.failed).length,
    );
  }

  @override
  Future<void> resetInFlight() async {
    for (final id in operations.keys.toList()) {
      operations[id] = operations[id]!.copyWith(inFlight: false);
    }
  }

  @override
  Future<ListMeta> readListMeta() async => meta;

  @override
  Future<void> writeListMeta(ListMeta value) async => meta = value;
}
