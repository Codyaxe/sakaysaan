import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import '../routes/routes_providers.dart';

/// Child screen of Settings ("About SakaySaan" -> Data Status), styled to
/// match the Figma Settings & Bookmarks design language.
class DataStatusScreen extends ConsumerWidget {
  const DataStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(dataStatusProvider);
    final metaAsync = ref.watch(metaProvider);
    final modeCountsAsync = ref.watch(allRouteCountsByModeProvider);
    final passengerType = ref.watch(passengerTypeProvider);
    final commutePrefs = ref.watch(commutePreferencesProvider);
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
        child: statusAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) =>
              Center(child: Text('Error loading data status: $err')),
          data: (summary) {
            final meta = metaAsync.value;
            final modeCounts =
                modeCountsAsync.value ?? const <TransportMode, int>{};
            final totalRoutes = modeCounts.values.fold<int>(0, (s, v) => s + v);
            final coverageText = meta == null
                ? AppStrings.noDataYet
                : '${meta.boundingBox.minLat.toStringAsFixed(2)}°..${meta.boundingBox.maxLat.toStringAsFixed(2)}°N, '
                      '${meta.boundingBox.minLng.toStringAsFixed(2)}°..${meta.boundingBox.maxLng.toStringAsFixed(2)}°E';
            final profileSummary = [
              passengerType.label,
              if (commutePrefs.maxBudgetPhp != null)
                'Budget ₱${commutePrefs.maxBudgetPhp!.toStringAsFixed(0)}'
              else
                'No budget cap',
              commutePrefs.preferenceLabel,
            ].join(' • ');

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SampleDataBanner(visible: summary.hasSampleData),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 30, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          size: 26,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Data Status',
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
                              'SakaySaan v1.1.0+2 • Dataset health, mode coverage, and table counts.',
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
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(30, 10, 30, 28),
                    children: [
                      _StatusMetricCard(
                        icon: Icons.android_rounded,
                        label: 'App version',
                        value: '1.1.0+2',
                        accentBadge: false,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.tag_rounded,
                        label: 'Data version',
                        value: AppStrings.textOrNoData(summary.dataVersion),
                        accentBadge: false,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.public_rounded,
                        label: 'Geographic bounds',
                        value: coverageText,
                        accentBadge: false,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.verified_user_outlined,
                        label: 'Release data state',
                        value: summary.hasSampleData
                            ? 'Contains sample rows'
                            : 'Production ready',
                        accentBadge: summary.hasSampleData,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.route_outlined,
                        label: 'Routes with zero stops',
                        value: '${summary.routesWithZeroStops}',
                        accentBadge: true,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.location_off_outlined,
                        label: 'Places lacking coordinates',
                        value: '${summary.placesLackingCoordinates}',
                        accentBadge: true,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.verified_outlined,
                        label: 'Oldest last_verified date',
                        value: AppStrings.textOrNoData(
                          summary.oldestLastVerified,
                        ),
                        accentBadge: false,
                      ),
                      const SizedBox(height: 10),
                      _StatusMetricCard(
                        icon: Icons.person_pin_circle_outlined,
                        label: 'Active commute profile',
                        value: profileSummary,
                        accentBadge: false,
                      ),
                      if (meta?.source != null &&
                          meta!.source!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _StatusMetricCard(
                          icon: Icons.source_outlined,
                          label: 'Primary dataset source',
                          value: meta.source!,
                          accentBadge: false,
                        ),
                      ],
                      if (modeCounts.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Routes by Vehicle Type',
                                style: TextStyle(
                                  fontSize: 20,
                                  height: 28 / 20,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                            ),
                            Text(
                              '$totalRoutes total',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: dimmerColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final mode in TransportMode.values)
                          if ((modeCounts[mode] ?? 0) > 0) ...[
                            _ModeCountItem(
                              mode: mode,
                              count: modeCounts[mode] ?? 0,
                            ),
                            const SizedBox(height: 8),
                          ],
                      ],
                      const SizedBox(height: 16),
                      Text(
                        'Record Counts per Table',
                        style: TextStyle(
                          fontSize: 20,
                          height: 28 / 20,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final entry
                          in summary.tableCounts.entries.indexed) ...[
                        if (entry.$1 > 0) const SizedBox(height: 10),
                        _TableCountItem(
                          tableName: entry.$2.key,
                          count: entry.$2.value,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatusMetricCard extends StatelessWidget {
  const _StatusMetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accentBadge,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool accentBadge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;

    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 26, color: AppColors.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                height: 20 / 16,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: accentBadge
                    ? AppColors.accentSurface
                    : AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  fontWeight: FontWeight.w700,
                  color: accentBadge ? AppColors.accent : AppColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TableCountItem extends StatelessWidget {
  const _TableCountItem({required this.tableName, required this.count});

  final String tableName;
  final int count;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.table_rows_rounded, size: 22, color: dimmerColor),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              tableName,
              style: TextStyle(
                fontSize: 16,
                height: 20 / 16,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 14,
                height: 16 / 14,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeCountItem extends StatelessWidget {
  const _ModeCountItem({required this.mode, required this.count});

  final TransportMode mode;
  final int count;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final style = styleForTransportMode(mode);

    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          VehicleTypeLogo(mode: mode, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              mode.label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: style.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: style.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
