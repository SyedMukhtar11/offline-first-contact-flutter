import '../../../../core/utils/cancellation_token.dart';
import '../entities/contact.dart';
import '../entities/contact_draft.dart';
import '../entities/contact_results.dart';

/// Single entry point to contact data for the rest of the app.
///
/// Contract: **reads always come from local storage**. Network methods
/// ([refresh], [fetchNextPage], [searchRemote], [refreshContact]) only update
/// the local store; the streams then re-emit. Mutations are applied locally
/// first and synced in the background.
abstract interface class ContactRepository {
  /// Local contacts matching [query] (name/email), at most [limit] rows.
  Stream<ContactsSnapshot> watchContacts({
    String query = '',
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  });

  /// Emits null when the contact does not exist (or was deleted).
  Stream<Contact?> watchContact(String id);

  Future<Contact?> getContact(String id);

  /// Whether the server has more list pages than we have fetched so far.
  Future<bool> hasMoreRemotePages();

  /// Pushes pending changes, then re-fetches page one.
  /// Throws [AppFailure] (e.g. `OfflineFailure`) when it cannot.
  Future<PageResult> refresh();

  /// Fetches the next list page. Concurrent calls share one request.
  Future<PageResult> fetchNextPage();

  /// Fetches one page of server-side search results into the local store.
  Future<PageResult> searchRemote(
    String query, {
    required int skip,
    CancellationToken? cancel,
  });

  /// Best-effort refresh of one contact; never throws.
  Future<void> refreshContact(String id);

  Future<Contact> create(ContactDraft draft);

  Future<Contact> update(ContactDraft draft);

  /// Optimistic: the contact disappears from [watchContacts] immediately.
  Future<void> delete(String id);

  /// Re-queues failed sync operations (all, or those of one contact).
  Future<void> retryFailed({String? contactId});

  Stream<SyncSummary> watchSyncSummary();
}
