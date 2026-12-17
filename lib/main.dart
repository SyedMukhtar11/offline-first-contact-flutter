import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/di/injection.dart';
import 'features/contacts/data/datasources/sqflite_contacts_local_data_source.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The only awaits before the first frame: both are local and fast.
  final preferences = await SharedPreferences.getInstance();
  final database = await SqfliteContactsLocalDataSource.open();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        databaseProvider.overrideWithValue(database),
      ],
      child: const ContactsApp(),
    ),
  );
}
