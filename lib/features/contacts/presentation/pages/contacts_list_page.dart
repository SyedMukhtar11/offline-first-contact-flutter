import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_results.dart';
import '../controllers/contacts_list_controller.dart';
import '../controllers/contacts_list_state.dart';
import '../providers/contact_providers.dart';
import '../widgets/contact_tile.dart';
import '../widgets/delete_contact_dialog.dart';
import '../widgets/state_view.dart';
import '../widgets/sync_banner.dart';

class ContactsListPage extends ConsumerStatefulWidget {
  const ContactsListPage({super.key});

  @override
  ConsumerState<ContactsListPage> createState() => _ContactsListPageState();
}

class _ContactsListPageState extends ConsumerState<ContactsListPage> {
  static const double _loadMoreThreshold = 320;

  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  ContactsListController get _controller =>
      ref.read(contactsListControllerProvider.notifier);

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreThreshold) {
      unawaited(_controller.loadMore());
    }
  }

  /// Tall screens / landscape can show a full first page without any scroll
  /// extent, so no scroll event would ever request the next page.
  void _fillViewportIfNeeded() {
    if (!mounted || !_scroll.hasClients) return;
    final state = ref.read(contactsListControllerProvider);
    if (_scroll.position.maxScrollExtent <= 0 &&
        state.contacts.isNotEmpty &&
        state.hasMore &&
        !state.isLoadingMore &&
        state.loadMoreError == null) {
      unawaited(_controller.loadMore());
    }
  }

  Future<void> _onRefresh() async {
    final failure = await _controller.refresh();
    if (failure == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failure is OfflineFailure
              ? "You're offline. Showing saved contacts."
              : "Couldn't refresh. ${failure.message}",
        ),
      ),
    );
  }

  Future<void> _delete(Contact contact) async {
    final confirmed = await confirmDeleteContact(context, contact);
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(deleteContactProvider).call(contact.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Deleted ${contact.displayName}')));
  }

  void _onMenuAction(Contact contact, ContactMenuAction action) {
    switch (action) {
      case ContactMenuAction.edit:
        context.pushNamed(
          RouteNames.edit,
          pathParameters: {'id': contact.id},
        );
      case ContactMenuAction.delete:
        unawaited(_delete(contact));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ContactsListState>(contactsListControllerProvider, (_, __) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _fillViewportIfNeeded(),
      );
    });
    final state = ref.watch(contactsListControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          PopupMenuButton<ContactSort>(
            key: const Key('sortMenu'),
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            initialValue: state.sort,
            onSelected: _controller.setSort,
            itemBuilder: (context) => [
              for (final option in ContactSort.values)
                CheckedPopupMenuItem<ContactSort>(
                  value: option,
                  checked: option == state.sort,
                  child: Text(option.label),
                ),
            ],
          ),
          IconButton(
            tooltip: 'Toggle theme',
            icon: Icon(
              Theme.of(context).brightness == Brightness.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
            onPressed: () => ref
                .read(themeModeProvider.notifier)
                .toggle(Theme.of(context).brightness),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addContactButton'),
        onPressed: () => context.pushNamed(RouteNames.create),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('New'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: _SearchField(
                controller: _search,
                onChanged: _controller.onQueryChanged,
              ),
            ),
            if (state.isSearching ||
                (state.isRefreshing && state.contacts.isNotEmpty))
              const LinearProgressIndicator(minHeight: 2),
            const SyncBanner(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _onRefresh,
                child: _buildBody(state),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ContactsListState state) {
    if (state.showInitialLoading) {
      return const _SkeletonList(key: Key('loadingState'));
    }

    if (state.contacts.isEmpty) {
      if (state.isSearchActive) {
        return StateView(
          key: const Key('noResultsState'),
          icon: Icons.search_off,
          title: 'No matches',
          message: 'Nothing matches "${state.query}". '
              'Try a different name or email.',
        );
      }
      final error = state.error;
      if (error != null) {
        final offline = error is OfflineFailure;
        return StateView(
          key: const Key('errorState'),
          icon: offline ? Icons.cloud_off : Icons.error_outline,
          title: offline ? "You're offline" : "Couldn't load contacts",
          message: offline
              ? 'Connect to the internet to download your contacts. '
                  'Anything you add meanwhile is saved on this device.'
              : error.message,
          actionLabel: 'Try again',
          onAction: () => unawaited(_controller.refresh()),
        );
      }
      return const StateView(
        key: Key('emptyState'),
        icon: Icons.people_outline,
        title: 'No contacts yet',
        message: 'Tap New to add your first contact.',
      );
    }

    final contacts = state.contacts;
    return ListView.builder(
      key: const Key('contactsList'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: contacts.length + 1,
      itemBuilder: (context, index) {
        if (index == contacts.length) return _ListFooter(state: state);
        final contact = contacts[index];
        return ContactTile(
          key: ValueKey(contact.id),
          contact: contact,
          onTap: () => context.pushNamed(
            RouteNames.detail,
            pathParameters: {'id': contact.id},
          ),
          onMenuAction: (action) => _onMenuAction(contact, action),
        );
      },
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('searchField'),
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search by name or email',
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            if (value.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.clear),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            );
          },
        ),
      ),
    );
  }
}

class _ListFooter extends ConsumerWidget {
  const _ListFooter({required this.state});

  final ContactsListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.isLoadingMore) {
      return const Padding(
        key: Key('loadingFooter'),
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (state.loadMoreError != null) {
      return Padding(
        key: const Key('loadMoreError'),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              state.loadMoreError is OfflineFailure
                  ? "You're offline. More contacts will load when you "
                      'reconnect.'
                  : "Couldn't load more contacts.",
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () => unawaited(
                ref.read(contactsListControllerProvider.notifier).loadMore(),
              ),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}

/// Placeholder rows shown while the first page loads.
class _SkeletonList extends StatelessWidget {
  const _SkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width) => Container(
          width: width,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
          ),
        );
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 8,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(radius: 24, backgroundColor: color),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(160),
                  const SizedBox(height: 8),
                  bar(220),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
