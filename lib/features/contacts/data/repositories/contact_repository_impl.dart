import 'dart:async';
import 'dart:math' as math;

import '../../../../core/config/app_config.dart';
import '../../../../core/error/app_failure.dart';
import '../../../../core/network/connectivity_service.dart';
import '../../../../core/utils/cancellation_token.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/utils/watch_query.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_draft.dart';
import '../../domain/entities/contact_results.dart';
import '../../domain/repositories/contact_repository.dart';
import '../datasources/contacts_local_data_source.dart';
import '../datasources/contacts_remote_data_source.dart';
import '../local/stored_contact.dart';
import '../models/contact_dto.dart';
import '../sync/mutation_planner.dart';
import '../sync/sync_engine.dart';

/// Offline-first [ContactRepository].
///
/// * Reads: only from [ContactsLocalDataSource].
/// * Network fetches: write into the local store (never returned to callers).
/// * Mutations: written locally in one transaction together with their queue
///   entry, then the [SyncEngine] is nudged.
class ContactRepositoryImpl implements ContactRepository {
  ContactRepositoryImpl({
    required ContactsLocalDataSource local,
    required ContactsRemoteDataSource remote,
    required SyncEngine syncEngine,
    required ConnectivityService connectivity,
    AppConfig config = const AppConfig(),
    MutationPlanner planner = const MutationPlanner(),
    Clock? clock,
    IdGenerator? idGenerator,
  })  : _local = local,
        _remote = remote,
        _syncEngine = syncEngine,
        _connectivity = connectivity,
        _config = config,
        _planner = planner,
        _clock = clock ?? DateTime.now,
        _generateId = idGenerator ?? generateLocalId;

  final ContactsLocalDataSource _local;
  final ContactsRemoteDataSource _remote;
  final SyncEngine _syncEngine;
  final ConnectivityService _connectivity;
  final AppConfig _config;
  final MutationPlanner _planner;
  final Clock _clock;
  final IdGenerator _generateId;

  Future<PageResult>? _nextPageInFlight;

  // ------------------------------------------------------------------ reads

  @override
  Stream<ContactsSnapshot> watchContacts({
    String query = '',
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  }) {
    return watchQuery<ContactsSnapshot>(
      changes: _local.changes,
      read: () => _local.queryContacts(query: query, limit: limit, sort: sort),
    );
  }

  @override
  Stream<Contact?> watchContact(String id) {
    return watchQuery<Contact?>(
      changes: _local.changes,
      read: () => getContact(id),
    );
  }

  @override
  Future<Contact?> getContact(String id) async {
    final stored = await _local.getStored(id);
    if (stored == null || stored.deleted) return null;
    return stored.contact;
  }

  @override
  Stream<SyncSummary> watchSyncSummary() => _syncEngine.watchSummary();

  @override
  Future<bool> hasMoreRemotePages() async =>
      (await _local.readListMeta()).hasMore;

  // ---------------------------------------------------------------- network

  @override
  Future<PageResult> refresh() async {
    await _requireOnline();
    // Push local changes first so a stale server copy never races them.
    await _syncEngine.flush();

    final page = await _remote.fetchUsers(limit: _config.pageSize, skip: 0);
    await _importPage(page);

    final nextSkip = await _advanceCursor(
      reached: page.users.length,
      total: page.total,
    );
    return PageResult(
      fetched: page.users.length,
      hasMore: nextSkip < page.total,
    );
  }

  @override
  Future<PageResult> fetchNextPage() {
    // Single-flight: a second caller joins the request already on the wire.
    return _nextPageInFlight ??=
        _fetchNextPage().whenComplete(() => _nextPageInFlight = null);
  }

  Future<PageResult> _fetchNextPage() async {
    await _requireOnline();
    final meta = await _local.readListMeta();
    final page = await _remote.fetchUsers(
      limit: _config.pageSize,
      skip: meta.nextSkip,
    );
    await _importPage(page);

    final nextSkip = await _advanceCursor(
      reached: meta.nextSkip + page.users.length,
      total: page.total,
    );
    return PageResult(
      fetched: page.users.length,
      hasMore: page.users.isNotEmpty && nextSkip < page.total,
    );
  }

  /// Moves the persisted cursor forward, never backwards, atomically. A
  /// refresh and a next-page fetch can overlap; whichever finishes last must
  /// not rewind the other's progress.
  Future<int> _advanceCursor({required int reached, required int total}) {
    return _local.runExclusive(() async {
      final current = await _local.readListMeta();
      final nextSkip = math.max(current.nextSkip, reached);
      await _local.writeListMeta(ListMeta(nextSkip: nextSkip, total: total));
      return nextSkip;
    });
  }

  @override
  Future<PageResult> searchRemote(
    String query, {
    required int skip,
    CancellationToken? cancel,
  }) async {
    await _requireOnline();
    final page = await _remote.searchUsers(
      query: query,
      limit: _config.pageSize,
      skip: skip,
      cancel: cancel,
    );
    // A superseded search must not touch the store.
    if (cancel?.isCancelled ?? false) throw const CancelledFailure();
    await _importPage(page);
    final reached = skip + page.users.length;
    return PageResult(
      fetched: page.users.length,
      hasMore: page.users.isNotEmpty && reached < page.total,
    );
  }

  @override
  Future<void> refreshContact(String id) async {
    try {
      final stored = await _local.getStored(id);
      final remoteId = stored?.contact.remoteId;
      if (stored == null ||
          remoteId == null ||
          stored.deleted ||
          stored.contact.syncStatus != SyncStatus.synced ||
          (_config.remoteIsSimulated && stored.locallyEdited)) {
        return;
      }
      if (!await _connectivity.isOnline) return;
      final dto = await _remote.fetchUser(remoteId);
      await _local.upsertRemoteContacts(
        [StoredContact(contact: dto.toEntity())],
        preserveLocalEdits: _config.remoteIsSimulated,
      );
    } on AppFailure {
      // Best effort: the local copy is already on screen.
    }
  }

  Future<void> _importPage(RemoteUserPage page) {
    return _local.upsertRemoteContacts(
      [for (final dto in page.users) StoredContact(contact: dto.toEntity())],
      preserveLocalEdits: _config.remoteIsSimulated,
    );
  }

  Future<void> _requireOnline() async {
    if (!await _connectivity.isOnline) throw const OfflineFailure();
  }

  // -------------------------------------------------------------- mutations

  @override
  Future<Contact> create(ContactDraft draft) async {
    final now = _clock();
    final contact = Contact(
      id: _generateId(),
      name: draft.name,
      email: draft.email,
      phone: draft.phone,
      city: draft.city,
      company: draft.company,
      syncStatus: SyncStatus.pending,
      sortKey: -now.millisecondsSinceEpoch,
    );
    await _local.runExclusive(
      () => _local.apply(_planner.planCreate(contact, now)),
    );
    _syncEngine.requestFlush();
    return contact;
  }

  @override
  Future<Contact> update(ContactDraft draft) async {
    final id = draft.id;
    if (id == null) {
      throw const ValidationFailure('Cannot update a contact without an id.');
    }
    final updated = await _local.runExclusive(() async {
      final stored = await _local.getStored(id);
      if (stored == null || stored.deleted) {
        throw const ContactNotFoundFailure();
      }
      final write = _planner.planUpdate(
        stored: stored,
        draft: draft,
        operations: await _local.operationsFor(id),
        now: _clock(),
      );
      await _local.apply(write);
      return write.upserts.first.contact;
    });
    _syncEngine.requestFlush();
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    await _local.runExclusive(() async {
      final stored = await _local.getStored(id);
      if (stored == null) return;
      await _local.apply(
        _planner.planDelete(
          stored: stored,
          operations: await _local.operationsFor(id),
          now: _clock(),
        ),
      );
    });
    _syncEngine.requestFlush();
  }

  @override
  Future<void> retryFailed({String? contactId}) =>
      _syncEngine.retryFailed(contactId: contactId);
}
