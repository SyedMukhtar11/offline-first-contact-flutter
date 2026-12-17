import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';

/// Compact per-row sync indicator. Synced rows show nothing.
class SyncStatusIcon extends StatelessWidget {
  const SyncStatusIcon({super.key, required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (status) {
      case SyncStatus.synced:
        return const SizedBox.shrink();
      case SyncStatus.pending:
        return Tooltip(
          message: 'Waiting to sync',
          child: Icon(Icons.schedule, size: 20, color: scheme.tertiary),
        );
      case SyncStatus.failed:
        return Tooltip(
          message: 'Sync failed',
          child: Icon(Icons.error_outline, size: 20, color: scheme.error),
        );
    }
  }
}

extension SyncStatusLabel on SyncStatus {
  String get label => switch (this) {
        SyncStatus.synced => 'Synced',
        SyncStatus.pending => 'Waiting to sync',
        SyncStatus.failed => 'Sync failed',
      };
}
