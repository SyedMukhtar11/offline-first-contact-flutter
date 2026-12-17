import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_draft.dart';
import '../../domain/validation/contact_validator.dart';
import '../controllers/contact_form_controller.dart';
import '../providers/contact_providers.dart';

/// Create (no [contactId]) or edit (with [contactId]) form.
class ContactFormPage extends ConsumerWidget {
  const ContactFormPage({super.key, this.contactId});

  final String? contactId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = contactId;
    if (id == null) return const _ContactForm();

    return ref.watch(contactForEditProvider(id)).when(
          loading: () => Scaffold(
            appBar: AppBar(title: const Text('Edit contact')),
            body: const Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => Scaffold(
            appBar: AppBar(title: const Text('Edit contact')),
            body: const Center(child: Text("Couldn't load this contact.")),
          ),
          data: (contact) => contact == null
              ? Scaffold(
                  appBar: AppBar(title: const Text('Edit contact')),
                  body: const Center(
                    child: Text('This contact no longer exists.'),
                  ),
                )
              : _ContactForm(initial: contact),
        );
  }
}

class _ContactForm extends ConsumerStatefulWidget {
  const _ContactForm({this.initial});

  final Contact? initial;

  @override
  ConsumerState<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends ConsumerState<_ContactForm> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _city;
  late final TextEditingController _company;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.name);
    _email = TextEditingController(text: initial?.email);
    _phone = TextEditingController(text: initial?.phone);
    _city = TextEditingController(text: initial?.city);
    _company = TextEditingController(text: initial?.company);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _city.dispose();
    _company.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final isEditing = _isEditing;
    final result =
        await ref.read(contactFormControllerProvider.notifier).submit(
              ContactDraft(
                id: widget.initial?.id,
                name: _name.text,
                email: _email.text,
                phone: _phone.text,
                city: _city.text,
                company: _company.text,
              ),
            );

    switch (result) {
      case SubmitIgnored():
        return;
      case SubmitFailure(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
      case SubmitSuccess(:final contact):
        if (router.canPop()) router.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isEditing
                    ? 'Saved ${contact.displayName}'
                    : 'Added ${contact.displayName}',
              ),
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(contactFormControllerProvider).isSaving;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit contact' : 'New contact'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('nameField'),
                      controller: _name,
                      enabled: !saving,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(
                          ContactValidator.maxNameLength,
                        ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Full name *',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: ContactValidator.name,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('emailField'),
                      controller: _email,
                      enabled: !saving,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email *',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: ContactValidator.email,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('phoneField'),
                      controller: _phone,
                      enabled: !saving,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      decoration: const InputDecoration(
                        labelText: 'Phone *',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: ContactValidator.phone,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('cityField'),
                      controller: _city,
                      enabled: !saving,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'City',
                        prefixIcon: Icon(Icons.location_city_outlined),
                      ),
                      validator: ContactValidator.optionalText,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('companyField'),
                      controller: _company,
                      enabled: !saving,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      onFieldSubmitted: (_) => unawaited(_submit()),
                      decoration: const InputDecoration(
                        labelText: 'Company',
                        prefixIcon: Icon(Icons.business_outlined),
                      ),
                      validator: ContactValidator.optionalText,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('saveButton'),
                      onPressed: saving ? null : () => unawaited(_submit()),
                      child: saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
