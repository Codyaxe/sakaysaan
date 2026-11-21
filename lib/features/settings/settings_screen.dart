import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../alerts/alerts_screen.dart';
import '../fare_estimator/fare_estimator_screen.dart';
import '../routes/routes_screen.dart';
import '../tricycle_areas/tricycle_areas_screen.dart';
import 'data_status_screen.dart';

/// Implements Figma node 21:675 (Settings).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(30, 28, 30, 24),
        children: [
          Text(
            'Settings',
            style: TextStyle(
              fontSize: 32,
              height: 40 / 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.32,
              color: textColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Preferences and various flexbility. Personalize your navigation app.',
            style: TextStyle(
              fontSize: 14,
              height: 20 / 14,
              fontWeight: FontWeight.w500,
              color: dimmerColor,
            ),
          ),
          const SizedBox(height: 20),
          _SettingsMenuItem(
            icon: Icons.location_on_outlined,
            label: 'Locations',
            onTap: () => _openTransitDirectory(context),
          ),
          const SizedBox(height: 10),
          _SettingsMenuItem(
            icon: Icons.notifications_none_rounded,
            label: 'Notification',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Fare Alerts')),
                  body: const AlertsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsMenuItem(
            icon: Icons.accessibility_new_rounded,
            label: 'Accessibility',
            onTap: () => _showThemePicker(context, ref),
          ),
          const SizedBox(height: 10),
          _SettingsMenuItem(
            icon: Icons.language_rounded,
            label: 'Language',
            onTap: () {
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Language'),
                  content: const Text('English (default)'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          _SettingsMenuItem(
            icon: Icons.help_outline_rounded,
            label: 'About SakaySaan',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const DataStatusScreen(),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsMenuItem(
            icon: Icons.help_rounded,
            label: 'Help',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Fare Estimator')),
                  body: const FareEstimatorScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openTransitDirectory(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.directions_bus_outlined),
              title: const Text('Jeepney Routes'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Jeepney Routes')),
                      body: const RoutesScreen(),
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.electric_rickshaw_outlined),
              title: const Text('Tricycle Areas'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Tricycle Areas')),
                      body: const TricycleAreasScreen(),
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.calculate_outlined),
              title: const Text('Fare Estimator'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Fare Estimator')),
                      body: const FareEstimatorScreen(),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showThemePicker(BuildContext context, WidgetRef ref) {
    final current = ref.read(themeModeProvider);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Appearance & Theme'),
        content: SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('System')),
            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
          ],
          selected: {current},
          onSelectionChanged: (values) {
            ref.read(themeModeProvider.notifier).setThemeMode(values.first);
            Navigator.pop(ctx);
          },
        ),
      ),
    );
  }
}

class _SettingsMenuItem extends StatelessWidget {
  const _SettingsMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(icon, size: 28, color: textColor),
                const SizedBox(width: 20),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 20,
                      height: 28 / 20,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 28,
                  color: textColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
