import '../entities/contact_draft.dart';

/// Pure form validation, shared by the form's inline messages and by the
/// `SaveContact` use case (so invalid data can never reach the repository).
abstract final class ContactValidator {
  static const int maxNameLength = 120;
  static const int maxFieldLength = 80;

  static final RegExp _email = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9]"
    r'(?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
    r'(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$',
  );

  static final RegExp _phoneCharacters = RegExp(r'^\+?[0-9\s\-().]+$');

  static String? name(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Name is required';
    if (text.length > maxNameLength) {
      return 'Name must be $maxNameLength characters or fewer';
    }
    return null;
  }

  static String? email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Email is required';
    if (text.length > 254 || !_email.hasMatch(text)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? phone(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Phone number is required';
    final digits = text.replaceAll(RegExp(r'\D'), '');
    if (!_phoneCharacters.hasMatch(text) ||
        digits.length < 7 ||
        digits.length > 15) {
      return 'Enter a valid phone number (7-15 digits)';
    }
    return null;
  }

  static String? optionalText(String? value) {
    final text = value?.trim() ?? '';
    if (text.length > maxFieldLength) {
      return 'Must be $maxFieldLength characters or fewer';
    }
    return null;
  }

  /// First problem found in [draft], or null when it is valid.
  static String? firstError(ContactDraft draft) {
    return name(draft.name) ??
        email(draft.email) ??
        phone(draft.phone) ??
        optionalText(draft.city) ??
        optionalText(draft.company);
  }
}
