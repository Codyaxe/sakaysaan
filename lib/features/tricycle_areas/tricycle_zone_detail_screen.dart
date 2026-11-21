import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/metadata_footer.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'tricycle_areas_providers.dart';

class TricycleZoneDetailScreen extends ConsumerWidget {
  const TricycleZoneDetailScreen({
    super.key,
    required this.zoneId,
  });

  final String zoneId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(tricycleZoneDetailProvider(zoneId));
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
          error: (err, _) =>
              Center(child: Text('Error loading tricycle area: $err')),
          data: (detail) {
            if (detail == null) {
              return const Center(child: Text(AppStrings.noDataYet));
            }

            final zone = detail.zone;
            final places = detail.coveredPlaces;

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
                              'Tricycle Area Details',
                              style: TextStyle(
                                fontSize: 28,
                                height: 36 / 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.28,
                                color: textColor,
                              ),
                            ),
                            Text(
                              'Zone boundaries and covered destinations.',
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
                            Text(
                              zone.name,
                              style: TextStyle(
                                fontSize: 22,
                                height: 28 / 22,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Description',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppStrings.textOrNoData(zone.description),
                              style: TextStyle(
                                fontSize: 15,
                                height: 20 / 15,
                                fontWeight: FontWeight.w500,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Boundary Notes',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppStrings.textOrNoData(zone.boundaryNotes),
                              style: TextStyle(
                                fontSize: 15,
                                height: 20 / 15,
                                fontWeight: FontWeight.w500,
                                color: textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      MetadataCard(
                        source: zone.source,
                        lastVerified: zone.lastVerified,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'Covered Places (${places.length})',
                        style: TextStyle(
                          fontSize: 20,
                          height: 28 / 20,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (places.isEmpty)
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
                        ...places.map(
                          (place) => Padding(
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
                                  const Icon(
                                    Icons.place_outlined,
                                    size: 28,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          place.name,
                                          style: TextStyle(
                                            fontSize: 18,
                                            height: 24 / 18,
                                            fontWeight: FontWeight.w600,
                                            color: textColor,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Category: ${AppStrings.textOrNoData(place.category)}',
                                          style: TextStyle(
                                            fontSize: 14,
                                            height: 18 / 14,
                                            fontWeight: FontWeight.w500,
                                            color: dimmerColor,
                                          ),
                                        ),
                                        Text(
                                          'Coordinates: ${AppStrings.formatCoordinates(place.latitude, place.longitude)}',
                                          style: TextStyle(
                                            fontSize: 13,
                                            height: 18 / 13,
                                            fontWeight: FontWeight.w500,
                                            color: dimmerColor,
                                          ),
                                        ),
                                        Text(
                                          'Verified: ${place.lastVerified}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            height: 18 / 13,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.accent,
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
