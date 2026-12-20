import 'dart:async';
import 'dart:developer' as developer;

import '../../../../core/error/app_failure.dart';
import '../../../../core/network/connectivity_service.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/utils/watch_query.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_results.dart';
import '../datasources/contacts_local_data_source.dart';
import '../datasources/contacts_remote_data_source.dart';
import '../local/local_write.dart';
import '../local/pending_operation.dart';
import '../local/stored_contact.dart';
import '../models/contact_dto.dart';
import 'sync_config.dart';

enum _Outcome { done, deferred, offline }

/// Drains the outbound queue.
///
/// * Single-flight: overlapping [flush] calls share one run and trigger one
///   extra pass, so ops never execute twice concurrently.
/// * Ops for one contact run strictly in order; a failed or backing-off op
///   blocks later ops of the *same* contact only.
/// * Network errors never lose data: the op stays queued and is retried with
///   exponential backoff, then parked as `failed` for the user.
/// * Offline is not a failure: when the device is offline the queue simply
///   pauses and resumes on the next connectivity event, without burning
///   retry attempts.
class SyncEngine {
  SyncEngine({
    required ContactsLocalDataSource local,
    required ContactsRemoteDataSource remote,
    required ConnectivityService connectivity,
    SyncConfig config = const SyncConfig(),
    Clock? clock,
  })  : _local = local,
        _remote = remote,
        _connectivity = connectivity,
        _config = config,
        _clock = clock ?? DateTime.now {
    _changesSubscription = _local.changes.listen((_) => _signal.add(null));
  }

  final ContactsLocalDataSource _local;
  final ContactsRemoteDataSource _remote;
  final ConnectivityService _connectivity;
  final SyncConfig _config;
  final Clock _clock;

  final StreamController<void> _signal = StreamController<void>.broadcast();
  late final StreamSubscription<void> _changesSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  Timer? _retryTimer;

  Future<void>? _running;
  bool _rerun = false;
  bool _syncing = false;
  bool _disposed = false;

  /// Call once at app start: recovers from a crash mid-request, listens for
  /// connectivity and performs the first flush.
  Future<void> start() async {
    await _local.resetInFlight();
    _connectivitySubscription = _connectivity.onStatusChanged.listen((online) {
      if (online) requestFlush();
    });
    requestFlush();
  }

  Future<void> dispose() async {
    _disposed = true;
    _retryTimer?.cancel();
    await _connectivitySubscription?.cancel();
    await _changesSubscription.cancel();
    await _signal.close();
  }

  /// Fire-and-forget flush; [flush] never throws.
  void requestFlush() {
    if (_disposed) return;
    unawaited(flush());
  }

  /// Runs the queue until nothing more can be done right now. Completes when
  /// the (possibly already running) drain finishes. Never throws.
  Future<void> flush() {
    final running = _running;
    if (running != null) {
      _rerun = true;
      return running;
    }
    return _running = _drain();
  }

  /// Aggregate queue state for the UI.
  Stream<SyncSummary> watchSummary() {
    return watchQuery<SyncSummary>(
      changes: _signal.stream,
      read: () async {
        final counts = await _local.operationCounts();
        return SyncSummary(
          pending: counts.pending,
          failed: counts.failed,
          isSyncing: _syncing,
        );
      },
    );
  }

  /// Gives failed operations a fresh set of attempts (all, or one contact's).
  Future<void> retryFailed({String? contactId}) async {
    await _local.runExclusive(() async {
      final now = _clock();
      final failed = (await _local.readQueue()).where((op) {
        return op.status == OperationStatus.failed &&
            (contactId == null || op.contactId == contactId);
      }).toList();
      if (failed.isEmpty) return;

      final contacts = <StoredContact>[];
      for (final id in failed.map((op) => op.contactId).toSet()) {
        final stored = await _local.getStored(id);
        if (stored != null) {
          contacts.add(
            stored.copyWith(
              contact: stored.contact.copyWith(syncStatus: SyncStatus.pending),
            ),
          );
        }
      }
      await _local.apply(
        LocalWrite(
          upserts: contacts,
          updateOperations: [
            for (final op in failed)
              op.copyWith(
                status: OperationStatus.pending,
                attempts: 0,
                nextAttemptAt: now,
                clearLastError: true,
                inFlight: false,
              ),
          ],
        ),
      );
    });
    requestFlush();
  }

  // ------------------------------------------------------------------ drain

  Future<void> _drain() async {
    try {
      do {
        _rerun = false;
        await _pass();
        await _scheduleNextAttempt();
      } while (_rerun && !_disposed);
    } catch (error, stackTrace) {
      developer.log(
        'Sync run aborted',
        name: 'SyncEngine',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      // No await between the loop check above and this reset, so a flush()
      // that arrives later always starts a new run instead of being lost.
      _running = null;
      _setSyncing(false);
    }
  }

  Future<void> _pass() async {
    var progressed = true;
    while (progressed && !_disposed) {
      progressed = false;
      final queue = await _local.readQueue();
      if (queue.isEmpty) return;

      final blockedContacts = <String>{};
      for (final op in queue) {
        if (_disposed) return;
        if (op.inFlight) {
          blockedContacts.add(op.contactId);
          continue;
        }

        final stored = await _local.getStored(op.contactId);
        if (stored == null) {
          await _local.apply(LocalWrite(removeOperationIds: [op.id]));
          progressed = true;
          continue;
        }

        // Deleting something the server never saw: nothing to send.
        if (op.type == OperationType.delete &&
            stored.contact.remoteId == null) {
          await _discardLocalOnlyContact(stored);
          progressed = true;
          continue;
        }

        if (blockedContacts.contains(op.contactId)) continue;
        if (op.status == OperationStatus.failed ||
            op.nextAttemptAt.isAfter(_clock())) {
          blockedContacts.add(op.contactId);
          continue;
        }
        if (!await _connectivity.isOnline) return;

        _setSyncing(true);
        switch (await _execute(op)) {
          case _Outcome.done:
            progressed = true;
          case _Outcome.deferred:
            blockedContacts.add(op.contactId);
          case _Outcome.offline:
            return;
        }
      }
    }
  }

  Future<void> _discardLocalOnlyContact(StoredContact stored) {
    return _local.runExclusive(() async {
      final operations = await _local.operationsFor(stored.contact.id);
      await _local.apply(
        LocalWrite(
          hardDeleteContactIds: [stored.contact.id],
          removeOperationIds: [for (final op in operations) op.id],
        ),
      );
    });
  }

  Future<_Outcome> _execute(PendingOperation queued) async {
    // 1. Claim the op (under the lock) and snapshot the row to send.
    final claim = await _local.runExclusive(() async {
      final fresh = await _local.getOperation(queued.id);
      if (fresh == null || fresh.inFlight) return null;
      final stored = await _local.getStored(fresh.contactId);
      if (stored == null) return null;
      final claimed = fresh.copyWith(inFlight: true);
      await _local.apply(LocalWrite(updateOperations: [claimed]));
      return (operation: claimed, contact: stored.contact);
    });
    // The op vanished (e.g. coalesced away by a delete): re-read the queue.
    if (claim == null) return _Outcome.done;

    // 2. Talk to the server WITHOUT holding the lock, so the UI can keep
    //    writing. Edits made meanwhile create new ops (see MutationPlanner).
    final int? remoteId;
    try {
      remoteId = await _send(claim.operation, claim.contact);
    } on AppFailure catch (failure) {
      return _fail(claim.operation, failure);
    } catch (error) {
      return _fail(claim.operation, UnknownFailure('$error'));
    }

    // The server already accepted the change. A local bookkeeping error here
    // must NOT be treated as a failed request (that would resend it); it is
    // logged and the op is recovered by `resetInFlight` on the next launch.
    try {
      await _complete(claim.operation, remoteId);
    } catch (error, stackTrace) {
      developer.log(
        'Could not record a successful sync',
        name: 'SyncEngine',
        error: error,
        stackTrace: stackTrace,
      );
      return _Outcome.deferred;
    }
    return _Outcome.done;
  }

  /// Performs the HTTP call; returns the server id of the contact.
  Future<int?> _send(PendingOperation op, Contact contact) async {
    final dto = ContactDto.fromContact(contact);
    switch (op.type) {
      case OperationType.create:
        return (await _remote.createUser(dto)).id;
      case OperationType.update:
        final updateId = contact.remoteId;
        if (updateId == null) {
          // A create must have been lost; send it as a create instead.
          return (await _remote.createUser(dto)).id;
        }
        try {
          await _remote.updateUser(updateId, dto);
          return updateId;
        } on ServerFailure catch (failure) {
          if (failure.statusCode != 404) rethrow;
          // The server no longer has the record. Local intent wins: recreate.
          return (await _remote.createUser(dto)).id;
        }
      case OperationType.delete:
        final deleteId = contact.remoteId;
        if (deleteId == null) return null;
        try {
          await _remote.deleteUser(deleteId);
        } on ServerFailure catch (failure) {
          // Already gone is the outcome we wanted: deletes are idempotent.
          if (failure.statusCode != 404) rethrow;
        }
        return deleteId;
    }
  }

  Future<void> _complete(PendingOperation op, int? remoteId) {
    return _local.runExclusive(() async {
      final stored = await _local.getStored(op.contactId);
      final others = (await _local.operationsFor(op.contactId))
          .where((other) => other.id != op.id)
          .toList();

      if (op.type == OperationType.delete) {
        await _local.apply(
          LocalWrite(
            hardDeleteContactIds: [op.contactId],
            removeOperationIds: [op.id, ...others.map((o) => o.id)],
            rememberDeletedRemoteIds: [if (remoteId != null) remoteId],
          ),
        );
        return;
      }

      if (stored == null) {
        await _local.apply(LocalWrite(removeOperationIds: [op.id]));
        return;
      }
      await _local.apply(
        LocalWrite(
          // Re-read inside the lock: keeps edits made during the request.
          upserts: [
            stored.copyWith(
              contact: stored.contact.copyWith(
                remoteId: remoteId,
                syncStatus: _statusFor(others),
              ),
            ),
          ],
          removeOperationIds: [op.id],
        ),
      );
    });
  }

  Future<_Outcome> _fail(PendingOperation op, AppFailure failure) async {
    // A transport error while the device is offline is not the op's fault.
    final transport = failure is OfflineFailure || failure is TimeoutFailure;
    final offlineNow = transport && !await _connectivity.isOnline;

    await _local.runExclusive(() async {
      final fresh = await _local.getOperation(op.id);
      if (fresh == null) return;
      final stored = await _local.getStored(fresh.contactId);

      if (offlineNow) {
        await _local.apply(
          LocalWrite(updateOperations: [fresh.copyWith(inFlight: false)]),
        );
        return;
      }

      final attempts = fresh.attempts + 1;
      final exhausted = failure.isPermanent || attempts >= _config.maxAttempts;
      final next = fresh.copyWith(
        inFlight: false,
        attempts: attempts,
        lastError: failure.message,
        status: exhausted ? OperationStatus.failed : OperationStatus.pending,
        nextAttemptAt: exhausted
            ? fresh.nextAttemptAt
            : _clock().add(_config.delayFor(attempts)),
      );
      await _local.apply(
        LocalWrite(
          updateOperations: [next],
          upserts: [
            if (exhausted && stored != null)
              stored.copyWith(
                contact: stored.contact.copyWith(syncStatus: SyncStatus.failed),
              ),
          ],
        ),
      );
    });
    return offlineNow ? _Outcome.offline : _Outcome.deferred;
  }

  SyncStatus _statusFor(List<PendingOperation> remaining) {
    if (remaining.any((op) => op.status == OperationStatus.failed)) {
      return SyncStatus.failed;
    }
    return remaining.isEmpty ? SyncStatus.synced : SyncStatus.pending;
  }

  /// Wakes the queue when the earliest backoff delay elapses.
  Future<void> _scheduleNextAttempt() async {
    _retryTimer?.cancel();
    if (_disposed) return;
    // While offline the connectivity listener restarts the queue; a timer
    // here would only spin.
    if (!await _connectivity.isOnline) return;
    final queue = await _local.readQueue();
    final waiting = queue
        .where((op) => op.status == OperationStatus.pending && op.attempts > 0)
        .map((op) => op.nextAttemptAt);
    if (waiting.isEmpty) return;
    final earliest = waiting.reduce((a, b) => a.isBefore(b) ? a : b);
    final delay = earliest.difference(_clock());
    if (_disposed) return;
    _retryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      requestFlush,
    );
  }

  void _setSyncing(bool value) {
    if (_syncing == value) return;
    _syncing = value;
    if (!_signal.isClosed) _signal.add(null);
  }
}
