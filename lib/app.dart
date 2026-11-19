import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_strings.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'features/alerts/alerts_screen.dart';
import 'features/assistant/assistant_screen.dart';
import 'features/fare_estimator/fare_estimator_screen.dart';
import 'features/routes/routes_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/tricycle_areas/tricycle_areas_screen.dart';

class SakaySaanApp extends ConsumerWidget {
  const SakaySaanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: const HomeShell(),
    );
  }
}

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  static const _titles = [
    'Jeepney Routes',
    'Tricycle Areas',
    'Fare Estimator',
    'Assistant',
    'Alerts',
  ];

  static const _screens = <Widget>[
    RoutesScreen(),
    TricycleAreasScreen(),
    FareEstimatorScreen(),
    AssistantScreen(),
    AlertsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = ref.watch(selectedTabProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[selectedIndex]),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) =>
            ref.read(selectedTabProvider.notifier).setTab(index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.directions_bus_outlined),
            selectedIcon: Icon(Icons.directions_bus),
            label: 'Routes',
          ),
          NavigationDestination(
            icon: Icon(Icons.electric_rickshaw_outlined),
            selectedIcon: Icon(Icons.electric_rickshaw),
            label: 'Tricycles',
          ),
          NavigationDestination(
            icon: Icon(Icons.calculate_outlined),
            selectedIcon: Icon(Icons.calculate),
            label: 'Fares',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Assistant',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
        ],
      ),
    );
  }
}
