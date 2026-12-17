import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';

/// Asks for confirmation before deleting. Resolves to true only on "Delete".
Future<bool> confirmDeleteContact(BuildContext context, Contact contact) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete contact?'),
      content: Text(
        '${contact.displayName} will be removed from this device and from the '
        'server the next time you are online.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
