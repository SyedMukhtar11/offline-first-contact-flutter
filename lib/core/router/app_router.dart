import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/contacts/presentation/pages/contact_detail_page.dart';
import '../../features/contacts/presentation/pages/contact_form_page.dart';
import '../../features/contacts/presentation/pages/contacts_list_page.dart';

/// Route names; navigate with `context.pushNamed(RouteNames.detail, ...)`.
abstract final class RouteNames {
  static const String list = 'list';
  static const String create = 'create';
  static const String detail = 'detail';
  static const String edit = 'edit';
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: RouteNames.list,
        builder: (context, state) => const ContactsListPage(),
        routes: [
          // Declared before ":id" so "new" is not captured as an id.
          GoRoute(
            path: 'contacts/new',
            name: RouteNames.create,
            builder: (context, state) => const ContactFormPage(),
          ),
          GoRoute(
            path: 'contacts/:id',
            name: RouteNames.detail,
            builder: (context, state) =>
                ContactDetailPage(contactId: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                name: RouteNames.edit,
                builder: (context, state) => ContactFormPage(
                  contactId: state.pathParameters['id'],
                ),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('Not found')),
      body: const Center(child: Text('This page does not exist.')),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});
