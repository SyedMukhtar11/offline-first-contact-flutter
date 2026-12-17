import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../features/contacts/data/datasources/contacts_local_data_source.dart';
import '../../features/contacts/data/datasources/contacts_remote_data_source.dart';
import '../../features/contacts/data/datasources/dio_contacts_remote_data_source.dart';
import '../../features/contacts/data/datasources/sqflite_contacts_local_data_source.dart';
import '../../features/contacts/data/repositories/contact_repository_impl.dart';
import '../../features/contacts/data/sync/sync_config.dart';
import '../../features/contacts/data/sync/sync_engine.dart';
import '../../features/contacts/domain/repositories/contact_repository.dart';
import '../config/app_config.dart';
import '../network/connectivity_service.dart';

/// Composition root. Everything the app depends on is built here and handed
/// out through providers, so widgets never construct or reach for singletons
/// and any layer can be replaced with `ProviderScope(overrides: ...)`.

final appConfigProvider = Provider<AppConfig>((ref) => const AppConfig());

final syncConfigProvider = Provider<SyncConfig>((ref) => const SyncConfig());

/// Must be overridden in `main()` with the instance obtained before runApp.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override sharedPreferencesProvider'),
);

/// Must be overridden in `main()` with the opened database.
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('Override databaseProvider'),
);

final connectivityServiceProvider = Provider<ConnectivityService>(
  (ref) => ConnectivityPlusService(),
);

final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final dio = Dio(
    BaseOptions(
      baseUrl: config.baseUrl,
      connectTimeout: config.connectTimeout,
      sendTimeout: config.connectTimeout,
      receiveTimeout: config.receiveTimeout,
      responseType: ResponseType.json,
      headers: <String, Object?>{'Accept': 'application/json'},
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final remoteDataSourceProvider = Provider<ContactsRemoteDataSource>(
  (ref) => DioContactsRemoteDataSource(ref.watch(dioProvider)),
);

final localDataSourceProvider = Provider<ContactsLocalDataSource>(
  (ref) => SqfliteContactsLocalDataSource(ref.watch(databaseProvider)),
);

/// Starts itself on first read (the app reads it at launch) and stops when the
/// container is disposed.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    local: ref.watch(localDataSourceProvider),
    remote: ref.watch(remoteDataSourceProvider),
    connectivity: ref.watch(connectivityServiceProvider),
    config: ref.watch(syncConfigProvider),
  );
  unawaited(engine.start());
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

final contactRepositoryProvider = Provider<ContactRepository>(
  (ref) => ContactRepositoryImpl(
    local: ref.watch(localDataSourceProvider),
    remote: ref.watch(remoteDataSourceProvider),
    syncEngine: ref.watch(syncEngineProvider),
    connectivity: ref.watch(connectivityServiceProvider),
    config: ref.watch(appConfigProvider),
  ),
);

/// Live connectivity for banners and empty states.
final isOnlineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = ref.watch(connectivityServiceProvider);
  yield await connectivity.isOnline;
  yield* connectivity.onStatusChanged;
});
