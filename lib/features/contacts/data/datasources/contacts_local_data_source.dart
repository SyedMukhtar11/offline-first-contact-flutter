import '../../domain/entities/contact_results.dart';
import '../local/local_write.dart';
import '../local/pending_operation.dart';
import '../local/stored_contact.dart';

/// Local persistence: contact rows, the sync outbox and pagination metadata.
abstract interface class ContactsLocalDataSource {
  /// Fires after every committed write.
  Stream<void> get changes;

  /// Serialises read-plan-write sequences. Not re-entrant.
  Future<T> runExclusive<T>(Future<T> Function() action);

  /// Visible (non-tombstoned) contacts matching [query] on name/email.
  Future<ContactsSnapshot> queryContacts({
    required String query,
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  });

  /// The row including tombstones, or null.
  Future<StoredContact?> getStored(String id);

  /// Imports server data without clobbering local state. Rows that are
  /// pending/failed, tombstoned, remembered as deleted or - when
  /// [preserveLocalEdits] - locally edited are left untouched.
  Future<void> upsertRemoteContacts(
    List<StoredContact> remote, {
    required bool preserveLocalEdits,
  });

  Future<void> apply(LocalWrite write);

  Future<List<PendingOperation>> readQueue();
  Future<List<PendingOperation>> operationsFor(String contactId);
  Future<PendingOperation?> getOperation(int id);
  Future<OperationCounts> operationCounts();

  /// Clears `inFlight` flags left behind by a crash or kill mid-request.
  Future<void> resetInFlight();

  Future<ListMeta> readListMeta();
  Future<void> writeListMeta(ListMeta meta);
}
