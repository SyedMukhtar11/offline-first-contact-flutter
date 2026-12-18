import 'package:contacts_manager/core/config/app_config.dart';
import 'package:contacts_manager/features/contacts/data/datasources/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/models/contact_dto.dart';
import 'package:contacts_manager/features/contacts/data/repositories/contact_repository_impl.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_config.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:mocktail/mocktail.dart';

import 'fake_connectivity.dart';
import 'in_memory_local_data_source.dart';

class MockRemoteDataSource extends Mock implements ContactsRemoteDataSource {}

/// Registers the fallback values mocktail needs for `any()` matchers.
void registerRemoteFallbacks() {
  registerFallbackValue(const ContactDto(name: '', email: '', phone: ''));
}

/// Wires the real repository and sync engine to an in-memory database and a
/// mocked remote, with a manually advanced clock.
class Harness {
  Harness({int pageSize = 2, SyncConfig syncConfig = const SyncConfig()}) {
    engine = SyncEngine(
      local: local,
      remote: remote,
      connectivity: connectivity,
      config: syncConfig,
      clock: () => now,
    );
    repository = ContactRepositoryImpl(
      local: local,
      remote: remote,
      syncEngine: engine,
      connectivity: connectivity,
      config: AppConfig(pageSize: pageSize),
      clock: () => now,
      idGenerator: () => 'l${++_ids}',
    );
  }

  final InMemoryContactsLocalDataSource local = InMemoryContactsLocalDataSource();
  final MockRemoteDataSource remote = MockRemoteDataSource();
  final FakeConnectivityService connectivity = FakeConnectivityService();

  late final SyncEngine engine;
  late final ContactRepositoryImpl repository;

  /// Controls "now" for backoff calculations; advance it to make ops due.
  DateTime now = DateTime(2025, 1, 1, 12);
  int _ids = 0;

  Contact? contact(String id) => local.rows[id]?.contact;

  Future<void> dispose() => engine.dispose();
}
