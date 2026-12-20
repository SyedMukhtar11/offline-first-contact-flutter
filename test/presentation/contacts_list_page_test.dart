import 'dart:async';

import 'package:contacts_manager/core/di/injection.dart';
import 'package:contacts_manager/core/error/app_failure.dart';
import 'package:contacts_manager/core/theme/app_theme.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_results.dart';
import 'package:contacts_manager/features/contacts/presentation/pages/contacts_list_page.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/contact_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/builders.dart';
import '../helpers/fake_connectivity.dart';
import '../helpers/fake_contact_repository.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pumpPage(
    WidgetTester tester,
    FakeContactRepository repo, {
    FakeConnectivityService? connectivity,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactRepositoryProvider.overrideWithValue(repo),
          connectivityServiceProvider
              .overrideWithValue(connectivity ?? FakeConnectivityService()),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const ContactsListPage(),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('shows a skeleton while the first page loads', (tester) async {
    final repo = FakeContactRepository()..refreshGate = Completer<PageResult>();
    await pumpPage(tester, repo);

    expect(find.byKey(const Key('loadingState')), findsOneWidget);
    expect(find.byKey(const Key('emptyState')), findsNothing);
  });

  testWidgets('renders contacts with name, email and phone', (tester) async {
    final repo = FakeContactRepository(
      contacts: [
        serverContact(1, name: 'Ada Lovelace'),
        serverContact(2, name: 'Alan Turing'),
      ],
    );
    await pumpPage(tester, repo);

    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('user2@example.com'), findsOneWidget);
    expect(find.text('+1 555-000-1001'), findsOneWidget);
  });

  testWidgets('shows the empty state when there is nothing', (tester) async {
    await pumpPage(tester, FakeContactRepository());
    expect(find.byKey(const Key('emptyState')), findsOneWidget);
  });

  testWidgets('offline first run shows an offline error and can retry',
      (tester) async {
    final repo = FakeContactRepository()..refreshError = const OfflineFailure();
    await pumpPage(
      tester,
      repo,
      connectivity: FakeConnectivityService(online: false),
    );

    expect(find.byKey(const Key('errorState')), findsOneWidget);
    expect(find.text("You're offline"), findsOneWidget);
    expect(find.byKey(const Key('offlineBanner')), findsOneWidget);

    repo.refreshError = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    repo.setContacts([serverContact(1, name: 'Ada Lovelace')]);
    await settle(tester);

    expect(repo.refreshCalls, 2);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.byKey(const Key('errorState')), findsNothing);
  });

  testWidgets('search is debounced and filters local data', (tester) async {
    final repo = FakeContactRepository(
      contacts: [
        serverContact(1, name: 'Alice Smith'),
        serverContact(2, name: 'Bob Jones'),
      ],
    );
    await pumpPage(tester, repo);

    for (final text in ['a', 'al', 'ali']) {
      await tester.enterText(find.byKey(const Key('searchField')), text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repo.searchCalls, isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);

    expect(repo.searchCalls.map((c) => c.query), ['ali']);
    expect(find.text('Alice Smith'), findsOneWidget);
    expect(find.text('Bob Jones'), findsNothing);

    repo.searchCalls.single.completer
        .complete(const PageResult(fetched: 0, hasMore: false));
    await settle(tester);
  });

  testWidgets('delete asks for confirmation and removes the row',
      (tester) async {
    final repo = FakeContactRepository(
      contacts: [serverContact(1, name: 'Ada Lovelace')],
    );
    await pumpPage(tester, repo);

    await tester.tap(find.byType(PopupMenuButton<ContactMenuAction>));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);
    expect(find.text('Delete contact?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);

    expect(repo.deleted, ['r1']);
    expect(find.text('Ada Lovelace'), findsNothing);
  });

  testWidgets('sort menu reorders the list without any request',
      (tester) async {
    final repo = FakeContactRepository(
      contacts: [
        serverContact(1, name: 'Zed'),
        serverContact(2, name: 'Amy'),
      ],
    );
    await pumpPage(tester, repo);

    await tester.tap(find.byKey(const Key('sortMenu')));
    await settle(tester);
    await tester.tap(find.text('Name (A-Z)'));
    await settle(tester);

    expect(repo.requestedSorts, contains(ContactSort.name));
    expect(repo.searchCalls, isEmpty);
  });

  testWidgets('pending rows show a sync indicator', (tester) async {
    final repo = FakeContactRepository(
      contacts: [serverContact(1, status: SyncStatus.pending)],
    );
    await pumpPage(tester, repo);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
  });

  testWidgets('scrolling reveals more rows from the local database',
      (tester) async {
    final repo = FakeContactRepository(
      contacts: [for (var i = 1; i <= 45; i++) serverContact(i)],
    );
    await pumpPage(tester, repo);
    expect(repo.requestedLimits, contains(20));

    for (var i = 0; i < 6; i++) {
      await tester.drag(
        find.byKey(const Key('contactsList')),
        const Offset(0, -2000),
      );
      await settle(tester);
    }
    expect(repo.requestedLimits.any((limit) => limit >= 40), isTrue);
  });

  testWidgets('long names, unusual characters, small screen and 2x text '
      'do not overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = FakeContactRepository(
      contacts: [
        serverContact(
          1,
          name: 'Bartholomew ${'Longname' * 30} \u{1F600} \u0645\u062D\u0645\u062F',
          email: '${'very.long.address.' * 8}@example.com',
        ),
        serverContact(2, name: ''),
      ],
    );
    await pumpPage(tester, repo, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text('Unnamed contact'), findsOneWidget);
  });
}

/// Pumps a few frames without waiting for never-ending animations such as
/// progress indicators.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
