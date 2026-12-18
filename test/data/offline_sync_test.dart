import 'dart:async';

import 'package:contacts_manager/core/error/app_failure.dart';
import 'package:contacts_manager/features/contacts/data/local/pending_operation.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/builders.dart';
import '../helpers/harness.dart';

void main() {
  late Harness h;

  setUpAll(registerRemoteFallbacks);
  setUp(() => h = Harness());
  tearDown(() => h.dispose());

  void stubCreateOk({int id = 209}) {
    when(() => h.remote.createUser(any()))
        .thenAnswer((_) async => dto(id, name: 'Ada Lovelace'));
  }

  ContactDraft edited(String id, String name) => ContactDraft(
        id: id,
        name: name,
        email: 'ada@example.com',
        phone: '+44 20 7946 0958',
      );

  group('offline mutations', () {
    test('create while offline is stored locally and queued, not sent',
        () async {
      h.connectivity.setOnline(false);

      final created = await h.repository.create(adaDraft);
      await h.engine.flush();

      verifyNever(() => h.remote.createUser(any()));
      final snapshot = await h.repository.watchContacts(limit: 10).first;
      expect(snapshot.items.single.id, created.id);
      expect(snapshot.items.single.syncStatus, SyncStatus.pending);
      expect(h.local.operations.values.single.type, OperationType.create);
      final summary = await h.repository.watchSyncSummary().first;
      expect(summary.pending, 1);
    });

    test('queue is flushed when connectivity returns', () async {
      h.connectivity.setOnline(false);
      stubCreateOk();
      final created = await h.repository.create(adaDraft);

      h.connectivity.setOnline(true);
      await h.engine.flush();

      verify(() => h.remote.createUser(any())).called(1);
      expect(h.contact(created.id)!.syncStatus, SyncStatus.synced);
      expect(h.contact(created.id)!.remoteId, 209);
      expect(h.local.operations, isEmpty);
    });

    test('create then edit while offline sends ONE create with latest data',
        () async {
      h.connectivity.setOnline(false);
      stubCreateOk();
      final created = await h.repository.create(adaDraft);
      await h.repository.update(edited(created.id, 'Ada King'));
      expect(h.local.operations.length, 1);

      h.connectivity.setOnline(true);
      await h.engine.flush();

      final sent = verify(() => h.remote.createUser(captureAny())).captured;
      expect(sent, hasLength(1));
      expect((sent.single as dynamic).name, 'Ada King');
      verifyNever(() => h.remote.updateUser(any(), any()));
    });

    test('create then delete while offline never touches the server',
        () async {
      h.connectivity.setOnline(false);
      final created = await h.repository.create(adaDraft);
      await h.repository.delete(created.id);

      expect(h.local.rows, isEmpty);
      expect(h.local.operations, isEmpty);

      h.connectivity.setOnline(true);
      await h.engine.flush();
      verifyNever(() => h.remote.createUser(any()));
      verifyNever(() => h.remote.deleteUser(any()));
    });

    test('edit then delete of a synced contact sends only the delete',
        () async {
      h.local.rows['r1'] = stored(serverContact(1));
      h.connectivity.setOnline(false);
      when(() => h.remote.deleteUser(1)).thenAnswer((_) async {});

      await h.repository.update(edited('r1', 'Renamed'));
      await h.repository.delete('r1');

      expect(h.local.operations.values.map((o) => o.type), [
        OperationType.delete,
      ]);
      final visible = await h.repository.watchContacts(limit: 10).first;
      expect(visible.items, isEmpty);

      h.connectivity.setOnline(true);
      await h.engine.flush();

      verifyNever(() => h.remote.updateUser(any(), any()));
      verify(() => h.remote.deleteUser(1)).called(1);
      expect(h.local.rows, isEmpty);
      expect(h.local.deletedRemoteIds, contains(1));
    });

    test('updating a deleted contact fails with ContactNotFoundFailure',
        () async {
      h.local.rows['r1'] = stored(serverContact(1), deleted: true);
      expect(
        h.repository.update(edited('r1', 'Ghost')),
        throwsA(isA<ContactNotFoundFailure>()),
      );
    });
  });

  group('failures and backoff', () {
    test('server errors back off exponentially and keep the data', () async {
      when(() => h.remote.createUser(any()))
          .thenAnswer((_) async => throw const ServerFailure(500));
      final created = await h.repository.create(adaDraft);

      await h.engine.flush();
      var op = h.local.operations.values.single;
      expect(op.attempts, 1);
      expect(op.status, OperationStatus.pending);
      expect(op.nextAttemptAt, h.now.add(const Duration(seconds: 2)));
      expect(h.contact(created.id)!.syncStatus, SyncStatus.pending);

      // Not due yet: no second request.
      await h.engine.flush();
      verify(() => h.remote.createUser(any())).called(1);

      h.now = h.now.add(const Duration(seconds: 2));
      await h.engine.flush();
      op = h.local.operations.values.single;
      expect(op.attempts, 2);
      expect(op.nextAttemptAt, h.now.add(const Duration(seconds: 4)));
    });

    test('after max attempts the op is parked as failed, retry revives it',
        () async {
      when(() => h.remote.createUser(any()))
          .thenAnswer((_) async => throw const TimeoutFailure());
      final created = await h.repository.create(adaDraft);

      for (var i = 0; i < 5; i++) {
        await h.engine.flush();
        h.now = h.now.add(const Duration(minutes: 10));
      }

      expect(h.local.operations.values.single.status, OperationStatus.failed);
      expect(h.contact(created.id)!.syncStatus, SyncStatus.failed);
      expect((await h.repository.watchSyncSummary().first).failed, 1);

      // Failed ops are not retried automatically.
      await h.engine.flush();
      verify(() => h.remote.createUser(any())).called(5);

      stubCreateOk();
      await h.repository.retryFailed(contactId: created.id);
      await h.engine.flush();
      expect(h.contact(created.id)!.syncStatus, SyncStatus.synced);
      expect(h.local.operations, isEmpty);
    });

    test('permanent 4xx errors are parked immediately', () async {
      when(() => h.remote.createUser(any()))
          .thenAnswer((_) async => throw const ServerFailure(400));
      final created = await h.repository.create(adaDraft);
      await h.engine.flush();

      expect(h.local.operations.values.single.status, OperationStatus.failed);
      expect(h.contact(created.id)!.syncStatus, SyncStatus.failed);
    });

    test('losing connection mid-sync does not burn a retry attempt',
        () async {
      when(() => h.remote.createUser(any())).thenAnswer((_) async {
        h.connectivity.setOnline(false);
        throw const OfflineFailure();
      });
      await h.repository.create(adaDraft);
      await h.engine.flush();

      final op = h.local.operations.values.single;
      expect(op.attempts, 0);
      expect(op.inFlight, isFalse);
      expect(op.status, OperationStatus.pending);

      stubCreateOk();
      h.connectivity.setOnline(true);
      await h.engine.flush();
      expect(h.local.operations, isEmpty);
    });
  });

  group('ordering and conflicts', () {
    test('an edit made while the create is on the wire is sent afterwards',
        () async {
      final gate = Completer<void>();
      when(() => h.remote.createUser(any())).thenAnswer((_) async {
        await gate.future;
        return dto(209);
      });
      when(() => h.remote.updateUser(209, any()))
          .thenAnswer((_) async => dto(209));

      final created = await h.repository.create(adaDraft);
      final flushing = h.engine.flush();
      for (var i = 0;
          i < 50 && !h.local.operations.values.any((o) => o.inFlight);
          i++) {
        await pumpEventQueue();
      }
      expect(h.local.operations.values.any((o) => o.inFlight), isTrue);

      await h.repository.update(edited(created.id, 'Ada King'));
      gate.complete();
      await flushing;

      verify(() => h.remote.updateUser(209, any())).called(1);
      expect(h.local.operations, isEmpty);
      expect(h.contact(created.id)!.name, 'Ada King');
      expect(h.contact(created.id)!.syncStatus, SyncStatus.synced);
    });

    test('update answered by 404 recreates the contact (local intent wins)',
        () async {
      h.local.rows['r5'] = stored(serverContact(5));
      when(() => h.remote.updateUser(5, any()))
          .thenAnswer((_) async => throw const ServerFailure(404));
      stubCreateOk(id: 300);

      await h.repository.update(edited('r5', 'Five'));
      await h.engine.flush();

      expect(h.contact('r5')!.remoteId, 300);
      expect(h.contact('r5')!.syncStatus, SyncStatus.synced);
    });

    test('delete answered by 404 counts as success', () async {
      h.local.rows['r5'] = stored(serverContact(5));
      when(() => h.remote.deleteUser(5))
          .thenAnswer((_) async => throw const ServerFailure(404));

      await h.repository.delete('r5');
      await h.engine.flush();

      expect(h.local.rows, isEmpty);
      expect(h.local.operations, isEmpty);
    });
  });
}
