import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_failure.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_draft.dart';
import '../providers/contact_providers.dart';

class ContactFormState extends Equatable {
  const ContactFormState({this.isSaving = false});

  final bool isSaving;

  @override
  List<Object?> get props => [isSaving];
}

/// Result of a submit attempt, so the widget only has to react to it.
sealed class SubmitResult {
  const SubmitResult();
}

final class SubmitSuccess extends SubmitResult {
  const SubmitSuccess(this.contact);
  final Contact contact;
}

final class SubmitFailure extends SubmitResult {
  const SubmitFailure(this.failure);
  final AppFailure failure;
}

/// The submit was ignored because a save is already running.
final class SubmitIgnored extends SubmitResult {
  const SubmitIgnored();
}

final contactFormControllerProvider =
    NotifierProvider.autoDispose<ContactFormController, ContactFormState>(
  ContactFormController.new,
);

/// Owns the "saving" flag of the create/edit form.
class ContactFormController extends AutoDisposeNotifier<ContactFormState> {
  // A plain field rather than `state.isSaving`: it flips synchronously, before
  // any rebuild, so a rapid double-tap on Save cannot slip through.
  bool _saving = false;
  bool _disposed = false;

  @override
  ContactFormState build() {
    ref.onDispose(() => _disposed = true);
    return const ContactFormState();
  }

  Future<SubmitResult> submit(ContactDraft draft) async {
    if (_saving) return const SubmitIgnored();
    _saving = true;
    state = const ContactFormState(isSaving: true);
    try {
      final contact = await ref.read(saveContactProvider).call(draft);
      return SubmitSuccess(contact);
    } on AppFailure catch (failure) {
      return SubmitFailure(failure);
    } finally {
      _saving = false;
      // The provider is auto-disposed once the form closes; guard the write.
      if (!_disposed) state = const ContactFormState();
    }
  }
}
