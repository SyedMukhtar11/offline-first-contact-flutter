import 'package:equatable/equatable.dart';

import '../../domain/entities/contact.dart';

/// A contact row as stored, including bookkeeping the UI never sees.
class StoredContact extends Equatable {
  const StoredContact({
    required this.contact,
    this.deleted = false,
    this.locallyEdited = false,
  });

  final Contact contact;

  /// Tombstone: the user deleted the contact but the delete has not synced
  /// yet. Tombstoned rows are hidden from every query.
  final bool deleted;

  /// The user created or edited this contact on the device. Used to keep
  /// local edits when the (simulated) server returns stale data.
  final bool locallyEdited;

  StoredContact copyWith({
    Contact? contact,
    bool? deleted,
    bool? locallyEdited,
  }) {
    return StoredContact(
      contact: contact ?? this.contact,
      deleted: deleted ?? this.deleted,
      locallyEdited: locallyEdited ?? this.locallyEdited,
    );
  }

  @override
  List<Object?> get props => [contact, deleted, locallyEdited];
}

/// Persisted pagination cursor for the unfiltered list.
class ListMeta extends Equatable {
  const ListMeta({this.nextSkip = 0, this.total});

  final int nextSkip;

  /// Total reported by the server; null until the first page arrives.
  final int? total;

  bool get hasMore {
    final known = total;
    return known == null || nextSkip < known;
  }

  @override
  List<Object?> get props => [nextSkip, total];
}
