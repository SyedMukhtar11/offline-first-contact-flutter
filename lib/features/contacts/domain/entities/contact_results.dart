import 'package:equatable/equatable.dart';

import 'contact.dart';

/// A window onto the local table plus the total number of matching rows, so
/// the UI knows whether more local rows exist beyond the window.
class ContactsSnapshot extends Equatable {
  const ContactsSnapshot({required this.items, required this.total});

  final List<Contact> items;
  final int total;

  @override
  List<Object?> get props => [items, total];
}

/// Outcome of fetching one remote page.
class PageResult extends Equatable {
  const PageResult({required this.fetched, required this.hasMore});

  final int fetched;
  final bool hasMore;

  @override
  List<Object?> get props => [fetched, hasMore];
}

/// Aggregate state of the outbound sync queue.
class SyncSummary extends Equatable {
  const SyncSummary({
    this.pending = 0,
    this.failed = 0,
    this.isSyncing = false,
  });

  final int pending;
  final int failed;
  final bool isSyncing;

  @override
  List<Object?> get props => [pending, failed, isSyncing];
}
