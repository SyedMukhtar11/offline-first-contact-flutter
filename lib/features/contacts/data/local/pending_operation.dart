import 'package:equatable/equatable.dart';

enum OperationType { create, update, delete }

/// `pending` ops are waiting to run (possibly after a backoff delay);
/// `failed` ops exhausted their retries or hit a permanent error and wait for
/// the user to retry.
enum OperationStatus { pending, failed }

/// One entry in the outbound sync queue (the "outbox").
///
/// Operations carry no payload: when one runs, it sends the contact's *current*
/// local row. That makes coalescing edits trivial and means the server always
/// receives the latest data.
class PendingOperation extends Equatable {
  const PendingOperation({
    required this.id,
    required this.contactId,
    required this.type,
    required this.nextAttemptAt,
    required this.createdAt,
    this.status = OperationStatus.pending,
    this.attempts = 0,
    this.lastError,
    this.inFlight = false,
  });

  final int id;
  final String contactId;
  final OperationType type;
  final OperationStatus status;

  /// Number of failed attempts so far.
  final int attempts;

  /// Not eligible to run before this instant (exponential backoff).
  final DateTime nextAttemptAt;
  final DateTime createdAt;
  final String? lastError;

  /// True while a request for this operation is on the wire. Such an op must
  /// not be rewritten, so edits made meanwhile become a *new* operation.
  final bool inFlight;

  PendingOperation copyWith({
    OperationStatus? status,
    int? attempts,
    DateTime? nextAttemptAt,
    String? lastError,
    bool clearLastError = false,
    bool? inFlight,
  }) {
    return PendingOperation(
      id: id,
      contactId: contactId,
      type: type,
      createdAt: createdAt,
      status: status ?? this.status,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      inFlight: inFlight ?? this.inFlight,
    );
  }

  @override
  List<Object?> get props => [
        id,
        contactId,
        type,
        status,
        attempts,
        nextAttemptAt,
        createdAt,
        lastError,
        inFlight,
      ];
}

/// An operation that has not been inserted yet (no id).
class NewOperation extends Equatable {
  const NewOperation({
    required this.contactId,
    required this.type,
    required this.createdAt,
  });

  final String contactId;
  final OperationType type;
  final DateTime createdAt;

  @override
  List<Object?> get props => [contactId, type, createdAt];
}

class OperationCounts extends Equatable {
  const OperationCounts({this.pending = 0, this.failed = 0});

  final int pending;
  final int failed;

  @override
  List<Object?> get props => [pending, failed];
}
