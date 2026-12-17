import '../../../../core/error/app_failure.dart';
import '../entities/contact.dart';
import '../entities/contact_draft.dart';
import '../entities/contact_results.dart';
import '../repositories/contact_repository.dart';
import '../validation/contact_validator.dart';

/// Creates a contact when the draft has no id, otherwise edits it.
class SaveContact {
  const SaveContact(this._repository);
  final ContactRepository _repository;

  /// Throws [ValidationFailure] for invalid input, so invalid data can never
  /// reach storage even if a caller skips the form validators.
  Future<Contact> call(ContactDraft draft) async {
    final normalized = draft.normalized();
    final error = ContactValidator.firstError(normalized);
    if (error != null) throw ValidationFailure(error);
    return normalized.id == null
        ? _repository.create(normalized)
        : _repository.update(normalized);
  }
}

class DeleteContact {
  const DeleteContact(this._repository);
  final ContactRepository _repository;

  Future<void> call(String id) => _repository.delete(id);
}

class RetryFailedSync {
  const RetryFailedSync(this._repository);
  final ContactRepository _repository;

  Future<void> call({String? contactId}) =>
      _repository.retryFailed(contactId: contactId);
}

class WatchSyncSummary {
  const WatchSyncSummary(this._repository);
  final ContactRepository _repository;

  Stream<SyncSummary> call() => _repository.watchSyncSummary();
}
