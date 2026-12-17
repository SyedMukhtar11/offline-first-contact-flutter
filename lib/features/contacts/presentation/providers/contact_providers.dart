import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/injection.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contact_results.dart';
import '../../domain/usecases/read_contacts.dart';
import '../../domain/usecases/write_contacts.dart';

// Use cases ------------------------------------------------------------------

final watchContactsProvider = Provider<WatchContacts>(
  (ref) => WatchContacts(ref.watch(contactRepositoryProvider)),
);
final watchContactProvider = Provider<WatchContact>(
  (ref) => WatchContact(ref.watch(contactRepositoryProvider)),
);
final getContactProvider = Provider<GetContact>(
  (ref) => GetContact(ref.watch(contactRepositoryProvider)),
);
final hasMoreContactsProvider = Provider<HasMoreContacts>(
  (ref) => HasMoreContacts(ref.watch(contactRepositoryProvider)),
);
final refreshContactsProvider = Provider<RefreshContacts>(
  (ref) => RefreshContacts(ref.watch(contactRepositoryProvider)),
);
final loadNextContactsPageProvider = Provider<LoadNextContactsPage>(
  (ref) => LoadNextContactsPage(ref.watch(contactRepositoryProvider)),
);
final searchContactsRemotelyProvider = Provider<SearchContactsRemotely>(
  (ref) => SearchContactsRemotely(ref.watch(contactRepositoryProvider)),
);
final refreshContactDetailProvider = Provider<RefreshContactDetail>(
  (ref) => RefreshContactDetail(ref.watch(contactRepositoryProvider)),
);
final saveContactProvider = Provider<SaveContact>(
  (ref) => SaveContact(ref.watch(contactRepositoryProvider)),
);
final deleteContactProvider = Provider<DeleteContact>(
  (ref) => DeleteContact(ref.watch(contactRepositoryProvider)),
);
final retryFailedSyncProvider = Provider<RetryFailedSync>(
  (ref) => RetryFailedSync(ref.watch(contactRepositoryProvider)),
);
final watchSyncSummaryProvider = Provider<WatchSyncSummary>(
  (ref) => WatchSyncSummary(ref.watch(contactRepositoryProvider)),
);

// Streams --------------------------------------------------------------------

final syncSummaryProvider = StreamProvider<SyncSummary>(
  (ref) => ref.watch(watchSyncSummaryProvider).call(),
);

/// Live contact for the detail screen. Also kicks off a best-effort refresh
/// from the server; failures are ignored because the local copy is shown.
final contactDetailProvider =
    StreamProvider.autoDispose.family<Contact?, String>((ref, id) {
  unawaited(ref.read(refreshContactDetailProvider).call(id));
  return ref.watch(watchContactProvider).call(id);
});

/// One-shot read used to pre-fill the edit form.
final contactForEditProvider =
    FutureProvider.autoDispose.family<Contact?, String>(
  (ref, id) => ref.watch(getContactProvider).call(id),
);
