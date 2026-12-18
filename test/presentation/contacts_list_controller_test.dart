import 'dart:async';

import 'package:contacts_manager/core/config/app_config.dart';
import 'package:contacts_manager/core/di/injection.dart';
import 'package:contacts_manager/core/error/app_failure.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_results.dart';
import 'package:contacts_manager/features/contacts/presentation/controllers/contacts_list_controller.dart';
import 'package:contacts_manager/features/contacts/presentation/controllers/contacts_list_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/builders.dart';
import '../helpers/fake_contact_repository.dart';

void main() {
  const debounce = Duration(milliseconds: 10);
  late FakeContactRepository repo;
  late ProviderContainer container;

  ContactsListState read() => container.read(contactsListControllerProvider);
  ContactsListController controller() =>
      container.read(contactsListControllerProvider.notifier);

  Future<void> boot() async {
    container = ProviderContainer(
      overrides: [
        contactRepositoryProvider.overrideWithValue(repo),
        appConfigProvider.overrideWithValue(
          const AppConfig(pageSize: 2, searchDebounce: debounce),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(contactsListControllerProvider, (_, __) {});
    await pumpEventQueue();
  }

  Future<void> afterDebounce() =>
      Future<void>.delayed(debounce + const Duration(milliseconds: 30));

  test('offline first run with empty cache ends in an error state, not a '
      'spinner', () async {
    repo = FakeContactRepository()..refreshError = const OfflineFailure();
    await boot();

    final state = read();
    expect(state.hasLoadedLocal, isTrue);
    expect(state.showInitialLoading, isFalse);
    expect(state.contacts, isEmpty);
    expect(state.error, isA<OfflineFailure>());
  });

  test('shows cached rows immediately while the refresh is still running',
      () async {
    repo = FakeContactRepository(contacts: [serverContact(1)])
      ..refreshGate = Completer<PageResult>();
    await boot();

    expect(read().contacts, hasLength(1));
    expect(read().showInitialLoading, isFalse);
    expect(read().isRefreshing, isTrue);
  });

  test('rapid typing triggers a single debounced remote search', () async {
    repo = FakeContactRepository();
    await boot();

    controller()
      ..onQueryChanged('a')
      ..onQueryChanged('al')
      ..onQueryChanged('ali');
    expect(repo.searchCalls, isEmpty);

    await afterDebounce();
    expect(repo.searchCalls.map((c) => c.query), ['ali']);
  });

  test('a stale search response cannot overwrite the newer one', () async {
    repo = FakeContactRepository();
    await boot();

    controller().onQueryChanged('al');
    await afterDebounce();
    controller().onQueryChanged('ali');
    await afterDebounce();

    expect(repo.searchCalls, hasLength(2));
    expect(repo.searchCalls[0].token!.isCancelled, isTrue);

    // The newer request answers first, then the stale one arrives late.
    repo.searchCalls[1].completer
        .complete(const PageResult(fetched: 1, hasMore: false));
    await pumpEventQueue();
    repo.searchCalls[0].completer
        .complete(const PageResult(fetched: 5, hasMore: true));
    await pumpEventQueue();

    expect(read().query, 'ali');
    expect(read().remoteHasMore, isFalse);
    expect(read().isSearching, isFalse);
  });

  test('offline search keeps showing local matches', () async {
    repo = FakeContactRepository(
      contacts: [
        serverContact(1, name: 'Alice'),
        serverContact(2, name: 'Bob'),
      ],
    );
    await boot();

    controller().onQueryChanged('ali');
    await afterDebounce();
    repo.searchCalls.single.completer.completeError(const OfflineFailure());
    await pumpEventQueue();

    expect(read().contacts.map((c) => c.name), ['Alice']);
    expect(read().isSearching, isFalse);
    expect(read().error, isNull);
  });

  test('loadMore fetches a remote page once local rows are exhausted',
      () async {
    repo = FakeContactRepository(contacts: [serverContact(1), serverContact(2)])
      ..hasMore = true
      ..refreshResult = const PageResult(fetched: 2, hasMore: true)
      ..nextPageResult = const PageResult(fetched: 2, hasMore: true);
    await boot();

    await Future.wait([controller().loadMore(), controller().loadMore()]);

    expect(repo.nextPageCalls, 1);
    expect(read().remoteHasMore, isTrue);
  });

  test('loadMore failure is surfaced and can be retried', () async {
    repo = FakeContactRepository(contacts: [serverContact(1), serverContact(2)])
      ..hasMore = true
      ..refreshResult = const PageResult(fetched: 2, hasMore: true)
      ..nextPageError = const TimeoutFailure();
    await boot();

    await controller().loadMore();
    expect(read().loadMoreError, isA<TimeoutFailure>());
    expect(read().isLoadingMore, isFalse);

    repo
      ..nextPageError = null
      ..nextPageResult = const PageResult(fetched: 1, hasMore: false);
    await controller().loadMore();
    expect(read().loadMoreError, isNull);
    expect(read().remoteHasMore, isFalse);
  });

  test('reveals cached rows before asking the network', () async {
    repo = FakeContactRepository(
      contacts: [for (var i = 1; i <= 5; i++) serverContact(i)],
    )
      ..hasMore = true
      ..refreshResult = const PageResult(fetched: 2, hasMore: true);
    await boot();
    expect(read().contacts, hasLength(2));

    await controller().loadMore();
    await pumpEventQueue();

    expect(read().contacts, hasLength(4));
    expect(repo.nextPageCalls, 0);
  });

  test('changing the sort re-queries locally and resets the window', () async {
    repo = FakeContactRepository(
      contacts: [
        serverContact(1, name: 'Zed'),
        serverContact(2, name: 'Amy'),
      ],
    );
    await boot();
    expect(read().contacts.first.name, 'Zed');

    controller().setSort(ContactSort.name);
    await pumpEventQueue();

    expect(read().sort, ContactSort.name);
    expect(repo.requestedSorts.last, ContactSort.name);
    expect(repo.searchCalls, isEmpty);
    expect(repo.refreshCalls, 1);
  });
}
