import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/error/app_failure.dart';
import '../../../../core/utils/cancellation_token.dart';
import '../../domain/entities/contact_results.dart';
import '../providers/contact_providers.dart';
import 'contacts_list_state.dart';

final contactsListControllerProvider =
    NotifierProvider<ContactsListController, ContactsListState>(
  ContactsListController.new,
);

/// Drives the list screen.
///
/// The visible list is *always* a live query of the local database
/// ([_subscribe]). Network calls only fill that database; this class never
/// holds server data. Pagination therefore has two steps: reveal more local
/// rows ([_growWindow]) and, when local rows run out, fetch another remote
/// page (which makes more local rows appear).
class ContactsListController extends Notifier<ContactsListState> {
  StreamSubscription<ContactsSnapshot>? _subscription;
  Timer? _debounce;
  CancellationToken? _searchToken;
  final Completer<void> _firstSnapshot = Completer<void>();

  /// Bumped whenever the query changes. Async work captures the value it
  /// started with and discards its result if it no longer matches, so a slow
  /// response for "al" can never overwrite the state for "alice".
  int _generation = 0;
  int _searchSkip = 0;
  bool _disposed = false;

  /// A window growth is waiting for its query result; ignore further scroll
  /// events until it arrives so a fling cannot over-grow the window.
  bool _growing = false;

  AppConfig get _config => ref.read(appConfigProvider);

  @override
  ContactsListState build() {
    ref.onDispose(_dispose);
    final initial = ContactsListState(limit: _config.pageSize);
    scheduleMicrotask(_start);
    return initial;
  }

  void _dispose() {
    _disposed = true;
    _debounce?.cancel();
    _searchToken?.cancel();
    unawaited(_subscription?.cancel());
  }

  Future<void> _start() async {
    if (_disposed) return;
    _subscribe();
    await _firstSnapshot.future;
    if (_disposed) return;

    final hasMore = await ref.read(hasMoreContactsProvider).call();
    if (_disposed) return;
    state = state.copyWith(remoteHasMore: hasMore);
    await refresh();
  }

  void _subscribe() {
    unawaited(_subscription?.cancel());
    _subscription = ref
        .read(watchContactsProvider)
        .call(query: state.query, limit: state.limit, sort: state.sort)
        .listen(_onSnapshot, onError: _onSnapshotError);
  }

  /// The local query itself failed: stop showing a spinner and surface it.
  void _onSnapshotError(Object error, StackTrace stackTrace) {
    if (_disposed) return;
    _growing = false;
    if (!_firstSnapshot.isCompleted) _firstSnapshot.complete();
    state = state.copyWith(
      hasLoadedLocal: true,
      error: UnknownFailure('$error'),
    );
  }

  void _onSnapshot(ContactsSnapshot snapshot) {
    if (_disposed) return;
    state = state.copyWith(
      contacts: snapshot.items,
      totalLocal: snapshot.total,
      hasLoadedLocal: true,
    );
    _growing = false;
    if (!_firstSnapshot.isCompleted) _firstSnapshot.complete();
  }

  /// Changes the list order. Sorting happens in SQL on the local table, so it
  /// works offline and never needs a request.
  void setSort(ContactSort sort) {
    if (_disposed || sort == state.sort) return;
    state = state.copyWith(sort: sort, limit: _config.pageSize);
    _subscribe();
  }

  // ----------------------------------------------------------------- search

  /// Called on every keystroke; only the last value inside the debounce window
  /// is applied.
  void onQueryChanged(String raw) {
    _debounce?.cancel();
    final query = raw.trim();
    if (query == state.query) return;
    _debounce = Timer(_config.searchDebounce, () => _applyQuery(query));
  }

  void _applyQuery(String query) {
    if (_disposed || query == state.query) return;
    _generation++;
    _searchToken?.cancel();
    _searchToken = null;
    _searchSkip = 0;
    state = state.copyWith(
      query: query,
      limit: _config.pageSize,
      isSearching: false,
      isLoadingMore: false,
      clearError: true,
      clearLoadMoreError: true,
    );
    _subscribe();
    if (query.isEmpty) {
      unawaited(_restoreListCursor());
    } else {
      unawaited(_searchFirstPage());
    }
  }

  Future<void> _restoreListCursor() async {
    final generation = _generation;
    final hasMore = await ref.read(hasMoreContactsProvider).call();
    if (_disposed || generation != _generation) return;
    state = state.copyWith(remoteHasMore: hasMore);
  }

  /// Server-side search for page one. Local results are already on screen, so
  /// failures (offline, timeouts) are non-fatal and just leave them as is.
  Future<AppFailure?> _searchFirstPage() async {
    final generation = _generation;
    final token = _searchToken = CancellationToken();
    state = state.copyWith(isSearching: true);
    AppFailure? failure;
    try {
      final result = await ref.read(searchContactsRemotelyProvider).call(
            state.query,
            skip: 0,
            cancel: token,
          );
      if (_disposed || generation != _generation) return null;
      _searchSkip = result.fetched;
      state = state.copyWith(remoteHasMore: result.hasMore);
    } on AppFailure catch (error) {
      if (_disposed || generation != _generation) return null;
      failure = error;
    } catch (error) {
      if (_disposed || generation != _generation) return null;
      failure = UnknownFailure('$error');
    }
    state = state.copyWith(isSearching: false);
    return failure;
  }

  // ------------------------------------------------------- refresh & paging

  /// Initial load and pull-to-refresh. Resolves to the failure, if any, so
  /// the caller can show a snackbar when cached data is on screen.
  Future<AppFailure?> refresh() async {
    if (_disposed || state.isRefreshing) return null;
    if (state.isSearchActive) return _searchFirstPage();

    state = state.copyWith(isRefreshing: true, clearError: true);
    AppFailure? failure;
    var hasMore = state.remoteHasMore;
    try {
      final result = await ref.read(refreshContactsProvider).call();
      hasMore = result.hasMore;
    } on AppFailure catch (error) {
      failure = error;
    } catch (error) {
      failure = UnknownFailure('$error');
    }
    if (_disposed) return failure;
    state = state.copyWith(
      isRefreshing: false,
      remoteHasMore: hasMore,
      error: failure,
      clearError: failure == null,
    );
    return failure;
  }

  /// Called when the user scrolls near the end of the list.
  Future<void> loadMore() async {
    if (_disposed ||
        !state.hasLoadedLocal ||
        state.isLoadingMore ||
        state.isRefreshing) {
      return;
    }
    // Step 1: more rows already cached locally - just reveal them.
    if (state.contacts.length < state.totalLocal) {
      if (!_growing) _growWindow();
      return;
    }
    // Step 2: local rows exhausted - ask the server for the next page.
    if (!state.remoteHasMore) return;

    final generation = _generation;
    final query = state.query;
    state = state.copyWith(isLoadingMore: true, clearLoadMoreError: true);
    try {
      final PageResult result;
      if (query.isEmpty) {
        result = await ref.read(loadNextContactsPageProvider).call();
      } else {
        result = await ref.read(searchContactsRemotelyProvider).call(
              query,
              skip: _searchSkip,
              cancel: _searchToken,
            );
      }
      if (_disposed || generation != _generation) return;
      if (query.isNotEmpty) _searchSkip += result.fetched;
      state = state.copyWith(remoteHasMore: result.hasMore);
      if (result.fetched > 0) _growWindow();
    } on AppFailure catch (error) {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(loadMoreError: error);
    } catch (error) {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(loadMoreError: UnknownFailure('$error'));
    } finally {
      if (!_disposed && generation == _generation) {
        state = state.copyWith(isLoadingMore: false);
      }
    }
  }

  void _growWindow() {
    _growing = true;
    state = state.copyWith(limit: state.limit + _config.pageSize);
    _subscribe();
  }
}
