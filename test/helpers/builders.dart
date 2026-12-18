import 'package:contacts_manager/features/contacts/data/models/contact_dto.dart';
import 'package:contacts_manager/features/contacts/data/local/stored_contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';

/// A server-originated contact (`r<id>`), synced by default.
Contact serverContact(
  int id, {
  String? name,
  String? email,
  String? phone,
  SyncStatus status = SyncStatus.synced,
}) {
  return Contact(
    id: 'r$id',
    remoteId: id,
    name: name ?? 'User $id',
    email: email ?? 'user$id@example.com',
    phone: phone ?? '+1 555-000-${1000 + id}',
    syncStatus: status,
    sortKey: id,
  );
}

StoredContact stored(
  Contact contact, {
  bool deleted = false,
  bool locallyEdited = false,
}) =>
    StoredContact(
      contact: contact,
      deleted: deleted,
      locallyEdited: locallyEdited,
    );

ContactDto dto(int id, {String? name}) => ContactDto(
      id: id,
      name: name ?? 'User $id',
      email: 'user$id@example.com',
      phone: '+1 555-000-${1000 + id}',
    );

const ContactDraft adaDraft = ContactDraft(
  name: 'Ada Lovelace',
  email: 'ada@example.com',
  phone: '+44 20 7946 0958',
);
