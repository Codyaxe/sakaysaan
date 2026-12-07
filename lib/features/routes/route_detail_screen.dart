import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/metadata_footer.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../explore/explore_providers.dart';
import 'routes_providers.dart';

/// Selects [routeId] on the Explore map, switches to the Explore tab, and
/// returns to the root navigation shell so the route is immediately visible.
void showRouteOnExploreMap(
  BuildContext context,
  WidgetRef ref,
  String routeId,
) {
  ref.read(exploreUiProvider.notifier).selectMapRoute(
        routeId,
        dismissSearch: true,
      );
  ref.read(selectedTabProvider.notifier).setTab(0);
  Navigator.of(context).popUntil((route) => route.isFirst);
}

class RouteDetailScreen extends ConsumerWidget {
  const RouteDetailScreen({
    super.key,
    required this.routeId,
  });

  final String routeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(routeDetailProvider(routeId));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkBackground : AppColors.background;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        bottom: false,
        child: detailAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error loading route: $err')),
          data: (detail) {
            if (detail == null) {
              return const Center(child: Text(AppStrings.noDataYet));
            }

            final route = detail.route;
            final stops = detail.stops;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SampleDataBanner(visible: detail.hasSampleData),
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
                              'Route Details',
                              style: TextStyle(
                                fontSize: 28,
                                height: 36 / 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.28,
                                color: textColor,
                              ),
                            ),
                            Text(
                              'Origin, destination, and verified stop order.',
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
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                VehicleTypeLogo(mode: route.mode, size: 36),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: styleForTransportMode(route.mode)
                                        .color,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${route.mode.label} • ${route.code}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              route.name,
                              style: TextStyle(
                                fontSize: 22,
                                height: 28 / 22,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 14),
                            _InfoRow(
                              icon: Icons.trip_origin,
                              iconColor: AppColors.accent,
                              label: 'Origin',
                              value: AppStrings.textOrNoData(route.origin),
                              textColor: textColor,
                            ),
                            const SizedBox(height: 10),
                            _InfoRow(
                              icon: Icons.flag_outlined,
                              iconColor: AppColors.primary,
                              label: 'Destination',
                              value: AppStrings.textOrNoData(route.destination),
                              textColor: textColor,
                            ),
                            const SizedBox(height: 10),
                            _InfoRow(
                              icon: Icons.notes_outlined,
                              iconColor: dimmerColor,
                              label: 'Notes',
                              value: AppStrings.textOrNoData(route.notes),
                              textColor: textColor,
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: FilledButton.icon(
                                onPressed: () => showRouteOnExploreMap(
                                  context,
                                  ref,
                                  route.id,
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      styleForTransportMode(route.mode).color,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.map_rounded, size: 20),
                                label: const Text(
                                  'Show on Map',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      MetadataCard(
                        source: route.source,
                        lastVerified: route.lastVerified,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'Ordered Stops (${stops.length})',
                        style: TextStyle(
                          fontSize: 20,
                          height: 28 / 20,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (stops.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            AppStrings.noDataYet,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: dimmerColor,
                            ),
                          ),
                        )
                      else
                        ...stops.map(
                          (stop) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${stop.stopOrder}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          stop.stopName,
                                          style: TextStyle(
                                            fontSize: 18,
                                            height: 24 / 18,
                                            fontWeight: FontWeight.w600,
                                            color: textColor,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Coordinates: ${AppStrings.formatCoordinates(stop.latitude, stop.longitude)}',
                                          style: TextStyle(
                                            fontSize: 14,
                                            height: 18 / 14,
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
                          ),
                        ),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.textColor,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 10),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 15,
                height: 20 / 15,
                color: textColor,
              ),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(
                  text: value,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
