import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../domain/entities/contact.dart';
import '../providers/contact_providers.dart';
import '../widgets/contact_avatar.dart';
import '../widgets/delete_contact_dialog.dart';
import '../widgets/sync_status_icon.dart';

class ContactDetailPage extends ConsumerWidget {
  const ContactDetailPage({super.key, required this.contactId});

  final String contactId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(contactDetailProvider(contactId));

    return contact.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text("Couldn't load this contact.")),
      ),
      data: (contact) {
        if (contact == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('This contact no longer exists.')),
          );
        }
        return _DetailScaffold(contact: contact);
      },
    );
  }
}

class _DetailScaffold extends ConsumerWidget {
  const _DetailScaffold({required this.contact});

  final Contact contact;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmDeleteContact(context, contact);
    if (!confirmed || !context.mounted) return;
    // Capture everything needed before the page (and its ref) goes away.
    final delete = ref.read(deleteContactProvider);
    final messenger = ScaffoldMessenger.of(context);
    context.pop();
    await delete(contact.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Deleted ${contact.displayName}')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contact'),
        actions: [
          IconButton(
            key: const Key('editContactButton'),
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.pushNamed(
              RouteNames.edit,
              pathParameters: {'id': contact.id},
            ),
          ),
          IconButton(
            key: const Key('deleteContactButton'),
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => unawaited(_delete(context, ref)),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Center(child: ContactAvatar(contact: contact, radius: 48)),
                const SizedBox(height: 16),
                Text(
                  contact.displayName,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Center(child: _SyncChip(contact: contact)),
                const SizedBox(height: 24),
                _InfoRow(
                  icon: Icons.email_outlined,
                  label: 'Email',
                  value: contact.email,
                ),
                _InfoRow(
                  icon: Icons.phone_outlined,
                  label: 'Phone',
                  value: contact.phone,
                ),
                if (contact.city != null)
                  _InfoRow(
                    icon: Icons.location_city_outlined,
                    label: 'City',
                    value: contact.city!,
                  ),
                if (contact.company != null)
                  _InfoRow(
                    icon: Icons.business_outlined,
                    label: 'Company',
                    value: contact.company!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncChip extends ConsumerWidget {
  const _SyncChip({required this.contact});

  final Contact contact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (contact.syncStatus == SyncStatus.synced) {
      return const SizedBox.shrink();
    }
    final failed = contact.syncStatus == SyncStatus.failed;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Chip(
          avatar: SyncStatusIcon(status: contact.syncStatus),
          label: Text(contact.syncStatus.label),
        ),
        if (failed)
          TextButton(
            key: const Key('retrySyncButton'),
            onPressed: () => ref
                .read(retryFailedSyncProvider)
                .call(contactId: contact.id),
            child: const Text('Retry'),
          ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                SelectableText(
                  value.isEmpty ? 'Not provided' : value,
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
