import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_draft.dart';
import '../local/local_write.dart';
import '../local/pending_operation.dart';
import '../local/stored_contact.dart';

/// Pure functions that decide how a user action changes the contact row and
/// the sync queue. No I/O, so every conflict rule is unit-testable.
///
/// Rules (see README "Sync queue & conflict handling"):
///
/// | Local action                    | Queue state                     | Result                                         |
/// |---------------------------------|---------------------------------|------------------------------------------------|
/// | create                          | -                               | row + `create` op                              |
/// | edit                            | `create`/`update` waiting       | row rewritten, op reused (coalesced)           |
/// | edit                            | nothing / only in-flight ops    | row rewritten + new `update` op                |
/// | delete, never synced            | no op on the wire               | row + all ops removed, nothing is ever sent    |
/// | delete, synced (or in flight)   | any                             | row tombstoned, waiting ops dropped, `delete`  |
class MutationPlanner {
  const MutationPlanner();

  LocalWrite planCreate(Contact contact, DateTime now) {
    return LocalWrite(
      upserts: [StoredContact(contact: contact, locallyEdited: true)],
      addOperations: [
        NewOperation(
          contactId: contact.id,
          type: OperationType.create,
          createdAt: now,
        ),
      ],
    );
  }

  LocalWrite planUpdate({
    required StoredContact stored,
    required ContactDraft draft,
    required List<PendingOperation> operations,
    required DateTime now,
  }) {
    final updated = stored.copyWith(
      contact: stored.contact.applyDraft(draft),
      locallyEdited: true,
    );

    // An op that has not been sent yet can simply pick up the new data,
    // because ops read the current row when they run.
    final reusable = operations
        .where((op) => !op.inFlight && op.type != OperationType.delete)
        .toList();

    if (reusable.isEmpty) {
      return LocalWrite(
        upserts: [updated],
        addOperations: [
          NewOperation(
            contactId: stored.contact.id,
            type: OperationType.update,
            createdAt: now,
          ),
        ],
      );
    }

    final target = reusable.last;
    return LocalWrite(
      upserts: [updated],
      // A failed op gets a fresh start: the user just changed the data.
      updateOperations: target.status == OperationStatus.failed
          ? [
              target.copyWith(
                status: OperationStatus.pending,
                attempts: 0,
                nextAttemptAt: now,
                clearLastError: true,
              ),
            ]
          : const <PendingOperation>[],
    );
  }

  LocalWrite planDelete({
    required StoredContact stored,
    required List<PendingOperation> operations,
    required DateTime now,
  }) {
    if (stored.deleted) return LocalWrite.empty;

    final contactId = stored.contact.id;
    final hasRequestInFlight = operations.any((op) => op.inFlight);
    final waitingOperationIds =
        operations.where((op) => !op.inFlight).map((op) => op.id).toList();

    // Never reached the server and nothing is on the wire: there is nothing
    // to delete remotely, so forget the contact and its queued ops entirely.
    if (stored.contact.remoteId == null && !hasRequestInFlight) {
      return LocalWrite(
        hardDeleteContactIds: [contactId],
        removeOperationIds: waitingOperationIds,
      );
    }

    return LocalWrite(
      upserts: [
        stored.copyWith(
          contact: stored.contact.copyWith(syncStatus: SyncStatus.pending),
          deleted: true,
        ),
      ],
      // Queued creates/updates are moot once the contact is going away.
      removeOperationIds: waitingOperationIds,
      addOperations: [
        NewOperation(
          contactId: contactId,
          type: OperationType.delete,
          createdAt: now,
        ),
      ],
    );
  }
}
