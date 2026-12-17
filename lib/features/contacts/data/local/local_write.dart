import 'package:equatable/equatable.dart';

import 'pending_operation.dart';
import 'stored_contact.dart';

/// A set of changes applied to the database in ONE transaction, so a contact
/// row and its queue entries can never disagree after a crash.
///
/// Plans are computed by pure functions (see `MutationPlanner`) and executed by
/// `ContactsLocalDataSource.apply`.
class LocalWrite extends Equatable {
  const LocalWrite({
    this.upserts = const <StoredContact>[],
    this.hardDeleteContactIds = const <String>[],
    this.removeOperationIds = const <int>[],
    this.addOperations = const <NewOperation>[],
    this.updateOperations = const <PendingOperation>[],
    this.rememberDeletedRemoteIds = const <int>[],
  });

  static const LocalWrite empty = LocalWrite();

  final List<StoredContact> upserts;
  final List<String> hardDeleteContactIds;
  final List<int> removeOperationIds;
  final List<NewOperation> addOperations;

  /// Replaces the mutable fields (status, attempts, nextAttemptAt, lastError,
  /// inFlight) of existing operations.
  final List<PendingOperation> updateOperations;

  /// Server ids whose deletion the server acknowledged; they must never be
  /// re-imported from later list responses.
  final List<int> rememberDeletedRemoteIds;

  bool get isEmpty =>
      upserts.isEmpty &&
      hardDeleteContactIds.isEmpty &&
      removeOperationIds.isEmpty &&
      addOperations.isEmpty &&
      updateOperations.isEmpty &&
      rememberDeletedRemoteIds.isEmpty;

  @override
  List<Object?> get props => [
        upserts,
        hardDeleteContactIds,
        removeOperationIds,
        addOperations,
        updateOperations,
        rememberDeletedRemoteIds,
      ];
}
