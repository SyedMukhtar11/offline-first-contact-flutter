import 'package:equatable/equatable.dart';

/// User input from the create/edit form. [id] is null for a new contact.
class ContactDraft extends Equatable {
  const ContactDraft({
    required this.name,
    required this.email,
    required this.phone,
    this.id,
    this.city,
    this.company,
  });

  final String? id;
  final String name;
  final String email;
  final String phone;
  final String? city;
  final String? company;

  /// Trims everything and turns blank optional fields into null.
  ContactDraft normalized() {
    String? blankToNull(String? value) {
      final trimmed = value?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    }

    return ContactDraft(
      id: id,
      name: name.trim(),
      email: email.trim(),
      phone: phone.trim(),
      city: blankToNull(city),
      company: blankToNull(company),
    );
  }

  @override
  List<Object?> get props => [id, name, email, phone, city, company];
}
