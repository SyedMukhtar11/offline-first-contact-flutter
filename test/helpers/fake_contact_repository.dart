import 'dart:async';

import 'package:contacts_manager/core/error/app_failure.dart';
import 'package:contacts_manager/core/utils/cancellation_token.dart';
import 'package:contacts_manager/core/utils/watch_query.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_results.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contact_repository.dart';

class SearchCall {
  SearchCall(this.query, this.skip, this.token);

  final String query;
  final int skip;
  final CancellationToken? token;
  final Completer<PageResult> completer = Completer<PageResult>();
}

/// Hand-written repository double for presentation tests. Local reads are
/// real (filtering an in-memory list); network methods are scripted.
class FakeContactRepository implements ContactRepository {
  FakeContactRepository({List<Contact> contacts = const <Contact>[]})
      : _contacts = List<Contact>.of(contacts);

  final List<Contact> _contacts;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  // Scripting ----------------------------------------------------------------
  AppFailure? refreshError;
  Completer<PageResult>? refreshGate;
  PageResult refreshResult = const PageResult(fetched: 0, hasMore: false);
  bool hasMore = false;
  AppFailure? nextPageError;
  PageResult nextPageResult = const PageResult(fetched: 0, hasMore: false);
  Completer<Contact>? createGate;

  /// Search requests are held open until the test completes them.
  final List<SearchCall> searchCalls = <SearchCall>[];

  // Recording ----------------------------------------------------------------
  int refreshCalls = 0;
  int nextPageCalls = 0;
  final List<int> requestedLimits = <int>[];
  final List<ContactSort> requestedSorts = <ContactSort>[];
  final List<ContactDraft> created = <ContactDraft>[];
  final List<String> deleted = <String>[];

  void setContacts(List<Contact> contacts) {
    _contacts
      ..clear()
      ..addAll(contacts);
    _changes.add(null);
  }

  @override
  Stream<ContactsSnapshot> watchContacts({
    String query = '',
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  }) {
    requestedLimits.add(limit);
    requestedSorts.add(sort);
    final needle = query.toLowerCase();
    return watchQuery<ContactsSnapshot>(
      changes: _changes.stream,
      read: () async {
        final matches = _contacts
            .where(
              (c) => '${c.name} ${c.email}'.toLowerCase().contains(needle),
            )
            .toList();
        return ContactsSnapshot(
          items: matches.take(limit).toList(),
          total: matches.length,
        );
      },
    );
  }

  @override
  Stream<Contact?> watchContact(String id) => watchQuery<Contact?>(
        changes: _changes.stream,
        read: () => getContact(id),
      );

  @override
  Future<Contact?> getContact(String id) async {
    for (final contact in _contacts) {
      if (contact.id == id) return contact;
    }
    return null;
  }

  @override
  Future<bool> hasMoreRemotePages() async => hasMore;

  @override
  Future<PageResult> refresh() async {
    refreshCalls++;
    final gate = refreshGate;
    if (gate != null) return gate.future;
    final error = refreshError;
    if (error != null) throw error;
    return refreshResult;
  }

  @override
  Future<PageResult> fetchNextPage() async {
    nextPageCalls++;
    final error = nextPageError;
    if (error != null) throw error;
    return nextPageResult;
  }

  @override
  Future<PageResult> searchRemote(
    String query, {
    required int skip,
    CancellationToken? cancel,
  }) {
    final call = SearchCall(query, skip, cancel);
    searchCalls.add(call);
    return call.completer.future;
  }

  @override
  Future<void> refreshContact(String id) async {}

  @override
  Future<Contact> create(ContactDraft draft) async {
    created.add(draft);
    final gate = createGate;
    if (gate != null) return gate.future;
    final contact = Contact(
      id: 'l${created.length}',
      name: draft.name,
      email: draft.email,
      phone: draft.phone,
      syncStatus: SyncStatus.pending,
      sortKey: -created.length,
    );
    _contacts.insert(0, contact);
    _changes.add(null);
    return contact;
  }

  @override
  Future<Contact> update(ContactDraft draft) async =>
      throw UnimplementedError('update is not used by presentation tests');

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    _contacts.removeWhere((c) => c.id == id);
    _changes.add(null);
  }

  @override
  Future<void> retryFailed({String? contactId}) async {}

  @override
  Stream<SyncSummary> watchSyncSummary() => Stream<SyncSummary>.value(
        const SyncSummary(),
      );
}
