import 'package:equatable/equatable.dart';

import '../../../../core/error/app_failure.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_results.dart';

/// Everything the list screen needs to decide what to draw.
class ContactsListState extends Equatable {
  const ContactsListState({
    required this.limit,
    this.contacts = const <Contact>[],
    this.totalLocal = 0,
    this.query = '',
    this.sort = ContactSort.defaultOrder,
    this.hasLoadedLocal = false,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.isSearching = false,
    this.remoteHasMore = false,
    this.error,
    this.loadMoreError,
  });

  /// Size of the window onto the local table (grows as the user scrolls).
  final int limit;
  final List<Contact> contacts;

  /// Local rows matching [query], beyond or within the window.
  final int totalLocal;
  final String query;
  final ContactSort sort;

  /// The local database has answered at least once.
  final bool hasLoadedLocal;

  /// A first-page sync (initial load or pull-to-refresh) is running.
  final bool isRefreshing;
  final bool isLoadingMore;

  /// A server-side search request is running (local results are already shown).
  final bool isSearching;
  final bool remoteHasMore;

  /// Failure of the last first-page sync; only drives a full-screen error when
  /// there is nothing cached to show.
  final AppFailure? error;
  final AppFailure? loadMoreError;

  bool get isSearchActive => query.isNotEmpty;

  /// No data yet and still waiting for either the database or the first sync.
  bool get showInitialLoading =>
      !hasLoadedLocal || (contacts.isEmpty && isRefreshing);

  bool get hasMore => contacts.length < totalLocal || remoteHasMore;

  ContactsListState copyWith({
    int? limit,
    List<Contact>? contacts,
    int? totalLocal,
    String? query,
    ContactSort? sort,
    bool? hasLoadedLocal,
    bool? isRefreshing,
    bool? isLoadingMore,
    bool? isSearching,
    bool? remoteHasMore,
    AppFailure? error,
    bool clearError = false,
    AppFailure? loadMoreError,
    bool clearLoadMoreError = false,
  }) {
    return ContactsListState(
      limit: limit ?? this.limit,
      contacts: contacts ?? this.contacts,
      totalLocal: totalLocal ?? this.totalLocal,
      query: query ?? this.query,
      sort: sort ?? this.sort,
      hasLoadedLocal: hasLoadedLocal ?? this.hasLoadedLocal,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isSearching: isSearching ?? this.isSearching,
      remoteHasMore: remoteHasMore ?? this.remoteHasMore,
      error: clearError ? null : (error ?? this.error),
      loadMoreError:
          clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }

  @override
  List<Object?> get props => [
        limit,
        contacts,
        totalLocal,
        query,
        sort,
        hasLoadedLocal,
        isRefreshing,
        isLoadingMore,
        isSearching,
        remoteHasMore,
        error,
        loadMoreError,
      ];
}
