import 'package:equatable/equatable.dart';

import '../../domain/entities/contact.dart';

/// Wire representation of a DummyJSON user. Hand-written (de)serialization
/// keeps the model immutable without code generation.
class ContactDto extends Equatable {
  const ContactDto({
    required this.name,
    required this.email,
    required this.phone,
    this.id,
    this.avatarUrl,
    this.city,
    this.company,
  });

  /// Throws [FormatException] when the payload is not a user object.
  factory ContactDto.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) {
      throw FormatException('User payload has no integer "id"', json);
    }
    final first = _text(json['firstName']);
    final last = _text(json['lastName']);
    final address = json['address'];
    final company = json['company'];
    return ContactDto(
      id: id,
      name: [first, last].where((part) => part.isNotEmpty).join(' '),
      email: _text(json['email']),
      phone: _text(json['phone']),
      avatarUrl: _textOrNull(json['image']),
      city: address is Map<String, dynamic> ? _textOrNull(address['city']) : null,
      company:
          company is Map<String, dynamic> ? _textOrNull(company['name']) : null,
    );
  }

  factory ContactDto.fromContact(Contact contact) => ContactDto(
        id: contact.remoteId,
        name: contact.name,
        email: contact.email,
        phone: contact.phone,
        avatarUrl: contact.avatarUrl,
        city: contact.city,
        company: contact.company,
      );

  final int? id;
  final String name;
  final String email;
  final String phone;
  final String? avatarUrl;
  final String? city;
  final String? company;

  /// Server contact -> local row. Only valid for DTOs that carry an [id].
  Contact toEntity() {
    final remoteId = id;
    if (remoteId == null) {
      throw StateError('Cannot map a DTO without a server id to an entity.');
    }
    return Contact(
      id: 'r$remoteId',
      remoteId: remoteId,
      name: name,
      email: email,
      phone: phone,
      avatarUrl: avatarUrl,
      city: city,
      company: company,
      sortKey: remoteId,
    );
  }

  /// DummyJSON models a person as first + last name, the app as one field.
  /// The last word becomes the last name so "Mary Jane Watson" round-trips.
  Map<String, dynamic> toRequestBody() {
    final words =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final firstName = words.length > 1
        ? words.sublist(0, words.length - 1).join(' ')
        : (words.isEmpty ? '' : words.first);
    final lastName = words.length > 1 ? words.last : '';
    return <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'phone': phone,
      if (avatarUrl != null) 'image': avatarUrl,
      if (city != null) 'address': <String, dynamic>{'city': city},
      if (company != null) 'company': <String, dynamic>{'name': company},
    };
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static String? _textOrNull(Object? value) {
    final text = _text(value);
    return text.isEmpty ? null : text;
  }

  @override
  List<Object?> get props => [id, name, email, phone, avatarUrl, city, company];
}

/// One page of the paginated `/users` or `/users/search` response.
class RemoteUserPage extends Equatable {
  const RemoteUserPage({
    required this.users,
    required this.total,
    required this.skip,
  });

  final List<ContactDto> users;
  final int total;
  final int skip;

  @override
  List<Object?> get props => [users, total, skip];
}
