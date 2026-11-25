import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/constants/app_strings.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'data/db/app_database.dart';
import 'data/loader/json_data_loader.dart';
import 'data/repositories/sqlite_transit_repository.dart';
import 'data/services/distance_cache_store.dart';
import 'data/services/gemini_assistant_service.dart';
import 'data/services/ors_distance_service.dart';
import 'data/services/saved_trip_store.dart';
import 'features/assistant/assistant_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    final db = await AppDatabase.open();
    const loader = JsonDataLoader();
    await loader.importIfNeeded(db);

    final transitRepository = SqliteTransitRepository(db);
    final distanceService = OrsDistanceService(
      cacheStore: SqliteDistanceCacheStore(db),
    );

    runApp(
      ProviderScope(
        overrides: [
          transitRepositoryProvider.overrideWithValue(transitRepository),
          distanceServiceProvider.overrideWithValue(distanceService),
          roadRouteServiceProvider.overrideWithValue(distanceService),
          geocodingServiceProvider.overrideWithValue(distanceService),
          savedTripStoreProvider.overrideWithValue(SqliteSavedTripStore(db)),
          assistantServiceProvider.overrideWith(
            (ref) => GeminiAssistantService(
              repository: transitRepository,
              toolbox: ref.read(assistantToolboxProvider),
              readCommutePreferences: () =>
                  ref.read(commutePreferencesProvider),
              readPassengerType: () => ref.read(passengerTypeProvider),
            ),
          ),
        ],
        child: const SakaySaanApp(),
      ),
    );
  } catch (error) {
    runApp(_DataErrorApp(errorMessage: error.toString()));
  }
}

class _DataErrorApp extends StatelessWidget {
  const _DataErrorApp({required this.errorMessage});

  final String errorMessage;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appTitle,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Scaffold(
        appBar: AppBar(title: const Text('SakaySaan — Data Error')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text(
                'Failed to load local transit data',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              SelectableText(errorMessage),
            ],
          ),
        ),
      ),
    );
  }
}
