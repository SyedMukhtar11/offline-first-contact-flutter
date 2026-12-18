import 'dart:async';

import 'package:contacts_manager/core/di/injection.dart';
import 'package:contacts_manager/core/theme/app_theme.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/presentation/pages/contact_form_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/builders.dart';
import '../helpers/fake_contact_repository.dart';

void main() {
  Future<void> pumpForm(
    WidgetTester tester,
    FakeContactRepository repo, {
    String? contactId,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => ContactFormPage(contactId: contactId),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> fillValid(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('nameField')), 'Ada Lovelace');
    await tester.enterText(
      find.byKey(const Key('emailField')),
      'ada@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('phoneField')),
      '+44 20 7946 0958',
    );
  }

  testWidgets('empty submit shows inline errors and saves nothing',
      (tester) async {
    final repo = FakeContactRepository();
    await pumpForm(tester, repo);

    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pump();

    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Phone number is required'), findsOneWidget);
    expect(repo.created, isEmpty);
  });

  testWidgets('rejects an invalid email and phone', (tester) async {
    final repo = FakeContactRepository();
    await pumpForm(tester, repo);

    await tester.enterText(find.byKey(const Key('nameField')), 'Ada');
    await tester.enterText(find.byKey(const Key('emailField')), 'not-an-email');
    await tester.enterText(find.byKey(const Key('phoneField')), 'abc');
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.pump();

    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.textContaining('valid phone number'), findsOneWidget);
    expect(repo.created, isEmpty);
  });

  testWidgets('double-tapping Save submits exactly once', (tester) async {
    final repo = FakeContactRepository()..createGate = Completer<Contact>();
    await pumpForm(tester, repo);
    await fillValid(tester);

    // Two taps land before any frame is rebuilt.
    await tester.tap(find.byKey(const Key('saveButton')));
    await tester.tap(find.byKey(const Key('saveButton')), warnIfMissed: false);
    await tester.pump();

    expect(repo.created, hasLength(1));
    expect(repo.created.single.name, 'Ada Lovelace');

    repo.createGate!.complete(serverContact(1));
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('edit mode pre-fills the existing contact', (tester) async {
    final repo = FakeContactRepository(
      contacts: [serverContact(1, name: 'Grace Hopper')],
    );
    await pumpForm(tester, repo, contactId: 'r1');

    expect(find.text('Edit contact'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsOneWidget);
    expect(find.text('user1@example.com'), findsOneWidget);
  });
}
