import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';
import 'contact_avatar.dart';
import 'sync_status_icon.dart';

enum ContactMenuAction { edit, delete }

/// One list row: avatar, name, email, phone and sync state. Every text is
/// single-line with ellipsis inside an Expanded, so very long names, unusual
/// characters and large text scales cannot cause overflow.
class ContactTile extends StatelessWidget {
  const ContactTile({
    super.key,
    required this.contact,
    required this.onTap,
    required this.onMenuAction,
  });

  final Contact contact;
  final VoidCallback onTap;
  final ValueChanged<ContactMenuAction> onMenuAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
        child: Row(
          children: [
            ContactAvatar(contact: contact),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (contact.email.isNotEmpty)
                    Text(
                      contact.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                  if (contact.phone.isNotEmpty)
                    Text(
                      contact.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                  if (!contact.hasContactDetails)
                    Text('No contact details', style: secondary),
                ],
              ),
            ),
            SyncStatusIcon(status: contact.syncStatus),
            PopupMenuButton<ContactMenuAction>(
              tooltip: 'More actions',
              onSelected: onMenuAction,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: ContactMenuAction.edit,
                  child: Text('Edit'),
                ),
                PopupMenuItem(
                  value: ContactMenuAction.delete,
                  child: Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
