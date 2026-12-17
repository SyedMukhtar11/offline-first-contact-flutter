import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/injection.dart';
import '../providers/contact_providers.dart';

/// Thin status strip above the list: offline notice, sync progress and a
/// retry affordance for operations that gave up.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(isOnlineProvider).valueOrNull ?? true;
    final summary = ref.watch(syncSummaryProvider).valueOrNull;
    final scheme = Theme.of(context).colorScheme;

    final banners = <Widget>[];

    if (!online) {
      final waiting = summary == null ? 0 : summary.pending + summary.failed;
      banners.add(
        _Banner(
          key: const Key('offlineBanner'),
          icon: Icons.cloud_off,
          background: scheme.secondaryContainer,
          foreground: scheme.onSecondaryContainer,
          text: waiting > 0
              ? "You're offline. $waiting change${waiting == 1 ? '' : 's'} "
                  'will sync when you reconnect.'
              : "You're offline. Showing saved contacts.",
        ),
      );
    } else if (summary != null && summary.pending > 0) {
      banners.add(
        _Banner(
          key: const Key('syncingBanner'),
          icon: Icons.sync,
          background: scheme.tertiaryContainer,
          foreground: scheme.onTertiaryContainer,
          text: summary.isSyncing
              ? 'Syncing ${summary.pending} '
                  'change${summary.pending == 1 ? '' : 's'}...'
              : '${summary.pending} '
                  'change${summary.pending == 1 ? '' : 's'} waiting to sync.',
        ),
      );
    }

    if (summary != null && summary.failed > 0) {
      banners.add(
        _Banner(
          key: const Key('failedBanner'),
          icon: Icons.error_outline,
          background: scheme.errorContainer,
          foreground: scheme.onErrorContainer,
          text: "${summary.failed} change${summary.failed == 1 ? '' : 's'} "
              "couldn't sync.",
          actionLabel: 'Retry',
          onAction: () => ref.read(retryFailedSyncProvider).call(),
        ),
      );
    }

    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: banners);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: TextStyle(color: foreground))),
            if (actionLabel != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: foreground),
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}
