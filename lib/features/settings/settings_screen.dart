import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import '../alerts/alerts_screen.dart';
import '../fare_estimator/fare_estimator_screen.dart';
import '../routes/routes_providers.dart';
import '../routes/routes_screen.dart';
import 'data_status_screen.dart';
import 'help_screen.dart';

/// Implements Figma node 21:675 (Settings) with consistent app styling across
/// all Settings modals, dialogs, and child views.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;
    final statusAsync = ref.watch(dataStatusProvider);
    final hasSample = statusAsync.value?.hasSampleData ?? false;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SampleDataBanner(visible: hasSample),
          Expanded(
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
                  icon: Icons.person_outline_rounded,
                  label: 'Personal',
                  onTap: () => _showPersonalSheet(context),
                ),
                const SizedBox(height: 10),
                _SettingsMenuItem(
                  icon: Icons.location_on_outlined,
                  label: 'Vehicle Routes',
                  onTap: () => _openTransitDirectory(context),
                ),
                const SizedBox(height: 10),
                _SettingsMenuItem(
                  icon: Icons.notifications_none_rounded,
                  label: 'Notification',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const _SettingsChildShell(
                        title: 'Fare Alerts',
                        subtitle: 'Official fare history and notification preferences.',
                        child: AlertsScreen(),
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
                  onTap: () => _showLanguageSheet(context),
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
                      builder: (_) => const _SettingsChildShell(
                        title: 'Help',
                        subtitle: 'Commuter guide for routes, fares, and SakaySaan AI.',
                        child: HelpScreen(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showPersonalSheet(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppColors.darkBackground : AppColors.background;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final isDiscounted =
              ref.watch(passengerTypeProvider) == PassengerType.discounted;
          final prefs = ref.watch(commutePreferencesProvider);
          final cardColor = isDark ? AppColors.darkSurface : AppColors.surface;
          final strokeColor = isDark ? AppColors.darkStroke : AppColors.stroke;
          final maxHeight = MediaQuery.sizeOf(ctx).height * 0.85;

          return Container(
            constraints: BoxConstraints(maxHeight: maxHeight),
            padding: EdgeInsets.fromLTRB(
              30,
              11,
              30,
              20 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(30),
              ),
              boxShadow: AppColors.floatingShadow,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 57,
                        height: 4,
                        decoration: BoxDecoration(
                          color: textColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Personal',
                      style: TextStyle(
                        fontSize: 24,
                        height: 32 / 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.24,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Personalize fare discounts, trip budget, preferred vehicles, and speed priority for AI routing.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 20 / 14,
                        fontWeight: FontWeight.w500,
                        color: dimmerColor,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Material(
                      color: isDiscounted ? AppColors.accentSurface : cardColor,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => ref
                            .read(passengerTypeProvider.notifier)
                            .toggleDiscounted(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.discount_outlined,
                                size: 28,
                                color: isDiscounted
                                    ? AppColors.accent
                                    : AppColors.primary,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'PWD/Senior/Student Fare',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: isDiscounted
                                            ? AppColors.textPrimary
                                            : textColor,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isDiscounted
                                          ? '20% Discount Active (₱11.20 first 4 km + ₱1.60/km)'
                                          : 'Regular Fare (₱14.00 first 4 km + ₱2.00/km)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: isDiscounted
                                            ? AppColors.textPrimary
                                            : dimmerColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                key: const ValueKey(
                                  'pwd_senior_student_fare_switch',
                                ),
                                value: isDiscounted,
                                activeThumbColor: AppColors.accent,
                                onChanged: (_) => ref
                                    .read(passengerTypeProvider.notifier)
                                    .toggleDiscounted(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _PersonalBudgetCard(
                      budget: prefs.maxBudgetPhp,
                      cardColor: cardColor,
                      strokeColor: strokeColor,
                      textColor: textColor,
                      dimmerColor: dimmerColor,
                      onChanged: (val) => ref
                          .read(commutePreferencesProvider.notifier)
                          .setMaxBudgetPhp(val),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.directions_transit_outlined,
                                size: 24,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Preferred Transport',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ),
                              if (prefs.preferredModes.isNotEmpty)
                                TextButton(
                                  onPressed: () => ref
                                      .read(commutePreferencesProvider.notifier)
                                      .clearPreferredModes(),
                                  child: const Text('Any'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            prefs.preferredModes.isEmpty
                                ? 'All vehicle types considered.'
                                : 'Prioritizing: ${prefs.preferredModes.map((m) => m.label).join(', ')}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: dimmerColor,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 36,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: TransportMode.values.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) {
                                final mode = TransportMode.values[index];
                                final selected = prefs.preferredModes.contains(
                                  mode,
                                );
                                final style = styleForTransportMode(mode);
                                return FilterChip(
                                  avatar: VehicleTypeLogo(
                                    mode: mode,
                                    size: 18,
                                    showTag: false,
                                  ),
                                  label: Text(
                                    mode.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: selected
                                          ? Colors.white
                                          : textColor,
                                    ),
                                  ),
                                  selected: selected,
                                  showCheckmark: false,
                                  selectedColor: style.color,
                                  backgroundColor: sheetBg,
                                  side: BorderSide(
                                    color: selected ? style.color : strokeColor,
                                  ),
                                  onSelected: (_) => ref
                                      .read(commutePreferencesProvider.notifier)
                                      .togglePreferredMode(mode),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.tune_rounded,
                                size: 24,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Money vs. Speed Priority',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            prefs.preferenceLabel,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          Slider(
                            key: const ValueKey('money_speed_ratio_slider'),
                            value: prefs.moneyVsSpeedRatio,
                            divisions: 10,
                            activeColor: AppColors.primary,
                            label:
                                '${(prefs.moneyVsSpeedRatio * 100).round()}% speed',
                            onChanged: (value) => ref
                                .read(commutePreferencesProvider.notifier)
                                .setMoneyVsSpeedRatio(value),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  'Save Money',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: dimmerColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Balanced',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: dimmerColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Save Time',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: dimmerColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.directions_walk_rounded,
                                size: 24,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Walking Threshold',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ),
                              if ((prefs.maxWalkingKm - 1.2).abs() > 0.05)
                                TextButton(
                                  onPressed: () => ref
                                      .read(commutePreferencesProvider.notifier)
                                      .setMaxWalkingKm(1.2),
                                  child: const Text('Reset'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            prefs.walkingThresholdLabel,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          Slider(
                            key: const ValueKey('walking_threshold_slider'),
                            value: prefs.maxWalkingKm.clamp(0.2, 3.0),
                            min: 0.2,
                            max: 3.0,
                            divisions: 14,
                            activeColor: AppColors.primary,
                            label: '${prefs.maxWalkingKm.toStringAsFixed(1)} km',
                            onChanged: (value) => ref
                                .read(commutePreferencesProvider.notifier)
                                .setMaxWalkingKm(value),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final preset in [0.4, 0.8, 1.2, 2.0])
                                ChoiceChip(
                                  label: Text('${preset.toStringAsFixed(1)} km'),
                                  selected:
                                      (prefs.maxWalkingKm - preset).abs() < 0.05,
                                  onSelected: (_) => ref
                                      .read(commutePreferencesProvider.notifier)
                                      .setMaxWalkingKm(preset),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Material(
                      color: isDark ? AppColors.darkSurface : AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          Navigator.pop(ctx);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const _SettingsChildShell(
                                title: 'Fare Estimator',
                                subtitle: 'Calculate fares and travel times across all modes.',
                                child: FareEstimatorScreen(),
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.calculate_outlined,
                                size: 28,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Fare Estimator',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: textColor,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Calculate fares and travel times across all modes.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: dimmerColor,
                                      ),
                                    ),
                                  ],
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
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openTransitDirectory(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppColors.darkBackground : AppColors.background;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final countsAsync = ref.watch(visibleRouteCountsByModeProvider);
          final counts = countsAsync.value;
          final maxHeight = MediaQuery.sizeOf(ctx).height * 0.78;

          return Container(
            constraints: BoxConstraints(maxHeight: maxHeight),
            padding: const EdgeInsets.fromLTRB(30, 11, 30, 20),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(30),
              ),
              boxShadow: AppColors.floatingShadow,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 57,
                      height: 4,
                      decoration: BoxDecoration(
                        color: textColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Vehicle Routes',
                    style: TextStyle(
                      fontSize: 24,
                      height: 32 / 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.24,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Routes shown match where you are currently looking on the map.',
                    style: TextStyle(
                      fontSize: 14,
                      height: 20 / 14,
                      fontWeight: FontWeight.w500,
                      color: dimmerColor,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final mode in TransportMode.values) ...[
                            _VehicleDirectoryTile(
                              mode: mode,
                              visibleCount: counts?[mode],
                              onTap: () {
                                final style = styleForTransportMode(mode);
                                ref
                                    .read(routeSearchQueryProvider.notifier)
                                    .setQuery('');
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => _SettingsChildShell(
                                      title: style.routeDirectoryTitle,
                                      subtitle:
                                          'Browse nearby routes or search all routes.',
                                      child: RoutesScreen(modeFilter: mode),
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showThemePicker(BuildContext context, WidgetRef ref) {
    final current = ref.read(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppColors.darkBackground : AppColors.background;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(30, 11, 30, 28),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: AppColors.floatingShadow,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 57,
                  height: 4,
                  decoration: BoxDecoration(
                    color: textColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Accessibility',
                style: TextStyle(
                  fontSize: 24,
                  height: 32 / 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.24,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Choose your preferred display theme mode.',
                style: TextStyle(
                  fontSize: 14,
                  height: 20 / 14,
                  fontWeight: FontWeight.w500,
                  color: dimmerColor,
                ),
              ),
              const SizedBox(height: 16),
              _SettingsSelectableOptionTile(
                icon: Icons.brightness_auto_rounded,
                label: 'System',
                selected: current == ThemeMode.system,
                onTap: () {
                  ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(ThemeMode.system);
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 10),
              _SettingsSelectableOptionTile(
                icon: Icons.light_mode_outlined,
                label: 'Light',
                selected: current == ThemeMode.light,
                onTap: () {
                  ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(ThemeMode.light);
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 10),
              _SettingsSelectableOptionTile(
                icon: Icons.dark_mode_outlined,
                label: 'Dark',
                selected: current == ThemeMode.dark,
                onTap: () {
                  ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(ThemeMode.dark);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLanguageSheet(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppColors.darkBackground : AppColors.background;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(30, 11, 30, 28),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: AppColors.floatingShadow,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 57,
                  height: 4,
                  decoration: BoxDecoration(
                    color: textColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Language',
                style: TextStyle(
                  fontSize: 24,
                  height: 32 / 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.24,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Active application display language.',
                style: TextStyle(
                  fontSize: 14,
                  height: 20 / 14,
                  fontWeight: FontWeight.w500,
                  color: dimmerColor,
                ),
              ),
              const SizedBox(height: 16),
              _SettingsSelectableOptionTile(
                icon: Icons.language_rounded,
                label: 'English (default)',
                selected: true,
                onTap: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonalBudgetCard extends StatefulWidget {
  const _PersonalBudgetCard({
    required this.budget,
    required this.cardColor,
    required this.strokeColor,
    required this.textColor,
    required this.dimmerColor,
    required this.onChanged,
  });

  final double? budget;
  final Color cardColor;
  final Color strokeColor;
  final Color textColor;
  final Color dimmerColor;
  final ValueChanged<double?> onChanged;

  @override
  State<_PersonalBudgetCard> createState() => _PersonalBudgetCardState();
}

class _PersonalBudgetCardState extends State<_PersonalBudgetCard> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.budget != null ? widget.budget!.toStringAsFixed(0) : '',
    );
  }

  @override
  void didUpdateWidget(covariant _PersonalBudgetCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.budget != widget.budget) {
      final parsedCurrent = double.tryParse(_controller.text.trim());
      if (widget.budget == null && _controller.text.isNotEmpty) {
        _controller.clear();
      } else if (widget.budget != null && parsedCurrent != widget.budget) {
        _controller.text = widget.budget!.toStringAsFixed(0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const presets = <double?>[null, 20.0, 50.0, 100.0, 200.0];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet_outlined,
                size: 24,
                color: AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Max Trip Budget (PHP)',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: widget.textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in presets)
                ChoiceChip(
                  label: Text(
                    preset == null ? 'No limit' : '₱${preset.toInt()}',
                  ),
                  selected: widget.budget == preset,
                  onSelected: (_) {
                    if (preset == null) {
                      _controller.clear();
                    } else {
                      _controller.text = preset.toInt().toString();
                    }
                    widget.onChanged(preset);
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('personal_budget_input'),
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: widget.textColor,
            ),
            decoration: InputDecoration(
              prefixText: '₱ ',
              hintText: 'Custom max budget (e.g. 75)',
              hintStyle: TextStyle(color: widget.dimmerColor, fontSize: 14),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: widget.strokeColor),
              ),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _controller.clear();
                        widget.onChanged(null);
                      },
                    )
                  : null,
            ),
            onChanged: (raw) {
              final trimmed = raw.trim();
              if (trimmed.isEmpty) {
                widget.onChanged(null);
                return;
              }
              final parsed = double.tryParse(trimmed);
              if (parsed != null && parsed > 0) {
                widget.onChanged(parsed);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _VehicleDirectoryTile extends StatelessWidget {
  const _VehicleDirectoryTile({
    required this.mode,
    required this.visibleCount,
    required this.onTap,
  });

  final TransportMode mode;
  final int? visibleCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileColor = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;
    final style = styleForTransportMode(mode);
    final subtitleText = visibleCount == null
        ? 'Browse in map view'
        : (visibleCount == 0
              ? 'None in current map view'
              : '$visibleCount ${visibleCount == 1 ? 'route' : 'routes'} in map view');

    return Material(
      color: tileColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 59,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: VehicleTypeLogo(mode: mode, size: 38),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        style.routeDirectoryTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          height: 24 / 18,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 16 / 12,
                          fontWeight: FontWeight.w500,
                          color: visibleCount == 0
                              ? dimmerColor.withValues(alpha: 0.7)
                              : dimmerColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 28,
                  color: textColor,
                ),
              ),
            ],
          ),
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
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 59,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 7),
                      child: Icon(icon, size: 30, color: textColor),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        height: 28 / 20,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 28,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsSelectableOptionTile extends StatelessWidget {
  const _SettingsSelectableOptionTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? AppColors.primary
        : (isDark ? AppColors.darkSurface : AppColors.surface);
    final fg = selected
        ? Colors.white
        : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(icon, size: 26, color: fg),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 18,
                      height: 24 / 18,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 24,
                    color: Colors.white,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsChildShell extends StatelessWidget {
  const _SettingsChildShell({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkBackground : AppColors.background;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 30, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: textColor,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 28,
                            height: 36 / 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.28,
                            color: textColor,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 14,
                            height: 20 / 14,
                            fontWeight: FontWeight.w500,
                            color: dimmerColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
