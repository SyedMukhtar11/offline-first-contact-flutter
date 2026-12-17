import 'package:equatable/equatable.dart';

import 'contact_draft.dart';

/// Where a contact stands relative to the server.
enum SyncStatus { synced, pending, failed }

/// Immutable contact entity. The local database is the source of truth, so the
/// UI only ever sees instances built from local rows.
class Contact extends Equatable {
  const Contact({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.sortKey,
    this.remoteId,
    this.avatarUrl,
    this.city,
    this.company,
    this.syncStatus = SyncStatus.synced,
  });

  /// Stable local identifier. `r<n>` for server contacts, `l...` for contacts
  /// created on this device. It never changes, even after the server assigns a
  /// [remoteId].
  final String id;

  /// Server identifier; null until a locally created contact has synced.
  final int? remoteId;

  final String name;
  final String email;
  final String phone;
  final String? avatarUrl;
  final String? city;
  final String? company;
  final SyncStatus syncStatus;

  /// Ascending list order: locally created contacts (negative timestamps,
  /// newest first) precede server contacts (ordered by server id).
  final int sortKey;

  /// Never empty, so rows and headers always have something to render.
  String get displayName {
    final trimmed = name.trim();
    return trimmed.isEmpty ? 'Unnamed contact' : trimmed;
  }

  /// Up to two initials, safe for any script (works on runes, not UTF-16).
  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return '?';
    String first(String word) => String.fromCharCode(word.runes.first);
    final letters = words.length == 1
        ? first(words.first)
        : first(words.first) + first(words.last);
    return letters.toUpperCase();
  }

  bool get hasContactDetails => email.isNotEmpty || phone.isNotEmpty;

  Contact copyWith({
    int? remoteId,
    SyncStatus? syncStatus,
    String? name,
    String? email,
    String? phone,
    String? avatarUrl,
    String? city,
    String? company,
    int? sortKey,
  }) {
    return Contact(
      id: id,
      remoteId: remoteId ?? this.remoteId,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      city: city ?? this.city,
      company: company ?? this.company,
      syncStatus: syncStatus ?? this.syncStatus,
      sortKey: sortKey ?? this.sortKey,
    );
  }

  /// Applies an edit. Unlike [copyWith], optional fields cleared in the draft
  /// become null. The result is [SyncStatus.pending] because it now differs
  /// from the server.
  Contact applyDraft(ContactDraft draft) {
    return Contact(
      id: id,
      remoteId: remoteId,
      name: draft.name,
      email: draft.email,
      phone: draft.phone,
      avatarUrl: avatarUrl,
      city: draft.city,
      company: draft.company,
      syncStatus: SyncStatus.pending,
      sortKey: sortKey,
    );
  }

  ContactDraft toDraft() => ContactDraft(
        id: id,
        name: name,
        email: email,
        phone: phone,
        city: city,
        company: company,
      );

  @override
  List<Object?> get props => [
        id,
        remoteId,
        name,
        email,
        phone,
        avatarUrl,
        city,
        company,
        syncStatus,
        sortKey,
      ];
}
