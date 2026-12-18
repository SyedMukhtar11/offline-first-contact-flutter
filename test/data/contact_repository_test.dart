import 'package:contacts_manager/core/error/app_failure.dart';
import 'package:contacts_manager/core/utils/cancellation_token.dart';
import 'package:contacts_manager/features/contacts/data/models/contact_dto.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/builders.dart';
import '../helpers/harness.dart';

void main() {
  late Harness h;

  setUpAll(registerRemoteFallbacks);
  setUp(() => h = Harness(pageSize: 2));
  tearDown(() => h.dispose());

  RemoteUserPage page(List<int> ids, {int total = 5, int skip = 0}) =>
      RemoteUserPage(
        users: [for (final id in ids) dto(id)],
        total: total,
        skip: skip,
      );

  group('pagination', () {
    test('first run offline with an empty cache fails fast, no request',
        () async {
      h.connectivity.setOnline(false);

      expect(h.repository.refresh(), throwsA(isA<OfflineFailure>()));
      expect(h.repository.fetchNextPage(), throwsA(isA<OfflineFailure>()));
      await pumpEventQueue();
      verifyNever(() => h.remote.fetchUsers(limit: 2, skip: 0));
      expect((await h.repository.watchContacts(limit: 10).first).items, isEmpty);
    });

    test('fetchNextPage stores rows and advances the cursor', () async {
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));
      when(() => h.remote.fetchUsers(limit: 2, skip: 2))
          .thenAnswer((_) async => page([3, 4], skip: 2));

      final first = await h.repository.fetchNextPage();
      expect(first.fetched, 2);
      expect(first.hasMore, isTrue);
      expect(h.local.meta.nextSkip, 2);

      await h.repository.fetchNextPage();
      expect(h.local.meta.nextSkip, 4);
      final snapshot = await h.repository.watchContacts(limit: 10).first;
      expect(snapshot.items.map((c) => c.id), ['r1', 'r2', 'r3', 'r4']);
    });

    test('concurrent fetchNextPage calls share one request', () async {
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));

      await Future.wait([
        h.repository.fetchNextPage(),
        h.repository.fetchNextPage(),
      ]);
      verify(() => h.remote.fetchUsers(limit: 2, skip: 0)).called(1);
    });

    test('reports no more pages after the last one', () async {
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2], total: 2));
      final result = await h.repository.fetchNextPage();
      expect(result.hasMore, isFalse);
      expect(await h.repository.hasMoreRemotePages(), isFalse);
    });

    test('a failed page leaves the cursor untouched', () async {
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => throw const TimeoutFailure());
      await expectLater(
        h.repository.fetchNextPage(),
        throwsA(isA<TimeoutFailure>()),
      );
      expect(h.local.meta.nextSkip, 0);
    });
  });

  group('importing server data never clobbers local state', () {
    test('pending local edits survive a refresh', () async {
      h.local.rows['r1'] = stored(
        serverContact(1, name: 'Edited Locally', status: SyncStatus.pending),
        locallyEdited: true,
      );
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));

      await h.repository.refresh();

      expect(h.contact('r1')!.name, 'Edited Locally');
      expect(h.contact('r2'), isNotNull);
    });

    test('synced local edits survive too (server is simulated)', () async {
      h.local.rows['r1'] = stored(
        serverContact(1, name: 'Edited And Synced'),
        locallyEdited: true,
      );
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));

      await h.repository.refresh();
      expect(h.contact('r1')!.name, 'Edited And Synced');
    });

    test('a deleted contact is not resurrected by the next refresh',
        () async {
      h.local.rows['r1'] = stored(serverContact(1));
      when(() => h.remote.deleteUser(1)).thenAnswer((_) async {});
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));

      await h.repository.delete('r1');
      await h.engine.flush();
      await h.repository.refresh();

      expect(h.contact('r1'), isNull);
      expect(h.contact('r2'), isNotNull);
    });

    test('refresh pushes pending changes before fetching', () async {
      when(() => h.remote.createUser(any()))
          .thenAnswer((_) async => dto(209));
      when(() => h.remote.fetchUsers(limit: 2, skip: 0))
          .thenAnswer((_) async => page([1, 2]));

      await h.repository.create(adaDraft);
      await h.repository.refresh();

      verifyInOrder([
        () => h.remote.createUser(any()),
        () => h.remote.fetchUsers(limit: 2, skip: 0),
      ]);
    });
  });

  group('search', () {
    test('local search works offline', () async {
      h.local.rows['r1'] = stored(serverContact(1, name: 'Alice Smith'));
      h.local.rows['r2'] = stored(serverContact(2, name: 'Bob Jones'));
      h.connectivity.setOnline(false);

      final byName =
          await h.repository.watchContacts(query: 'ali', limit: 10).first;
      final byEmail = await h.repository
          .watchContacts(query: 'USER2@example', limit: 10)
          .first;

      expect(byName.items.map((c) => c.id), ['r1']);
      expect(byEmail.items.map((c) => c.id), ['r2']);
    });

    test('a superseded remote search is discarded, not imported', () async {
      final token = CancellationToken();
      when(
        () => h.remote.searchUsers(
          query: 'al',
          limit: 2,
          skip: 0,
          cancel: token,
        ),
      ).thenAnswer((_) async {
        token.cancel();
        return page([1]);
      });

      await expectLater(
        h.repository.searchRemote('al', skip: 0, cancel: token),
        throwsA(isA<CancelledFailure>()),
      );
      expect(h.local.rows, isEmpty);
    });
  });

  test('refreshContact swallows failures', () async {
    h.local.rows['r1'] = stored(serverContact(1));
    when(() => h.remote.fetchUser(1))
        .thenAnswer((_) async => throw const ServerFailure(500));
    await h.repository.refreshContact('r1');
    expect(h.contact('r1')!.name, 'User 1');
  });
}
