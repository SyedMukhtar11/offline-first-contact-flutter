import 'package:contacts_manager/features/contacts/data/local/pending_operation.dart';
import 'package:contacts_manager/features/contacts/data/sync/mutation_planner.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/builders.dart';

void main() {
  const planner = MutationPlanner();
  final now = DateTime(2025, 1, 1);

  PendingOperation op(
    int id,
    OperationType type, {
    String contactId = 'c',
    OperationStatus status = OperationStatus.pending,
    bool inFlight = false,
    int attempts = 0,
  }) {
    return PendingOperation(
      id: id,
      contactId: contactId,
      type: type,
      status: status,
      attempts: attempts,
      inFlight: inFlight,
      nextAttemptAt: now,
      createdAt: now,
    );
  }

  Contact local({int? remoteId}) => Contact(
        id: 'c',
        remoteId: remoteId,
        name: 'Old Name',
        email: 'old@example.com',
        phone: '+1 555 000 1000',
        syncStatus: remoteId == null ? SyncStatus.pending : SyncStatus.synced,
        sortKey: -1,
      );

  const edit = ContactDraft(
    id: 'c',
    name: 'New Name',
    email: 'new@example.com',
    phone: '+1 555 000 2000',
    city: 'Paris',
  );

  group('planCreate', () {
    test('writes the row and a create operation', () {
      final write = planner.planCreate(local(), now);
      expect(write.upserts.single.contact.id, 'c');
      expect(write.upserts.single.locallyEdited, isTrue);
      expect(write.addOperations.single.type, OperationType.create);
    });
  });

  group('planUpdate', () {
    test('queues an update when nothing is waiting', () {
      final write = planner.planUpdate(
        stored: stored(local(remoteId: 7)),
        draft: edit,
        operations: const [],
        now: now,
      );
      expect(write.upserts.single.contact.name, 'New Name');
      expect(write.upserts.single.contact.city, 'Paris');
      expect(write.upserts.single.contact.syncStatus, SyncStatus.pending);
      expect(write.addOperations.single.type, OperationType.update);
    });

    test('coalesces into a waiting create (offline create then edit)', () {
      final write = planner.planUpdate(
        stored: stored(local()),
        draft: edit,
        operations: [op(1, OperationType.create)],
        now: now,
      );
      expect(write.addOperations, isEmpty);
      expect(write.updateOperations, isEmpty);
      expect(write.upserts.single.contact.name, 'New Name');
    });

    test('coalesces into a waiting update', () {
      final write = planner.planUpdate(
        stored: stored(local(remoteId: 7)),
        draft: edit,
        operations: [op(1, OperationType.update)],
        now: now,
      );
      expect(write.addOperations, isEmpty);
    });

    test('gives a failed op a fresh start when the user edits again', () {
      final write = planner.planUpdate(
        stored: stored(local(remoteId: 7)),
        draft: edit,
        operations: [
          op(
            1,
            OperationType.update,
            status: OperationStatus.failed,
            attempts: 5,
          ),
        ],
        now: now,
      );
      final reset = write.updateOperations.single;
      expect(reset.status, OperationStatus.pending);
      expect(reset.attempts, 0);
      expect(write.addOperations, isEmpty);
    });

    test('never rewrites an in-flight op: adds a follow-up update', () {
      final write = planner.planUpdate(
        stored: stored(local()),
        draft: edit,
        operations: [op(1, OperationType.create, inFlight: true)],
        now: now,
      );
      expect(write.addOperations.single.type, OperationType.update);
      expect(write.updateOperations, isEmpty);
    });

    test('clearing an optional field really clears it', () {
      const cleared = ContactDraft(
        id: 'c',
        name: 'New Name',
        email: 'new@example.com',
        phone: '+1 555 000 2000',
      );
      final write = planner.planUpdate(
        stored: stored(local(remoteId: 7).copyWith(city: 'Paris')),
        draft: cleared,
        operations: const [],
        now: now,
      );
      expect(write.upserts.single.contact.city, isNull);
    });
  });

  group('planDelete', () {
    test('forgets a never-synced contact without any network work', () {
      final write = planner.planDelete(
        stored: stored(local()),
        operations: [op(1, OperationType.create), op(2, OperationType.update)],
        now: now,
      );
      expect(write.hardDeleteContactIds, ['c']);
      expect(write.removeOperationIds, [1, 2]);
      expect(write.addOperations, isEmpty);
    });

    test('tombstones a synced contact and drops waiting edits', () {
      final write = planner.planDelete(
        stored: stored(local(remoteId: 7)),
        operations: [op(1, OperationType.update)],
        now: now,
      );
      expect(write.hardDeleteContactIds, isEmpty);
      expect(write.upserts.single.deleted, isTrue);
      expect(write.removeOperationIds, [1]);
      expect(write.addOperations.single.type, OperationType.delete);
    });

    test('keeps the in-flight create and queues a delete behind it', () {
      final write = planner.planDelete(
        stored: stored(local()),
        operations: [op(1, OperationType.create, inFlight: true)],
        now: now,
      );
      expect(write.removeOperationIds, isEmpty);
      expect(write.upserts.single.deleted, isTrue);
      expect(write.addOperations.single.type, OperationType.delete);
    });

    test('is a no-op for an already deleted contact', () {
      final write = planner.planDelete(
        stored: stored(local(remoteId: 7), deleted: true),
        operations: const [],
        now: now,
      );
      expect(write.isEmpty, isTrue);
    });
  });
}
