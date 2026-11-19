import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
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

    return Scaffold(
      appBar: AppBar(title: const Text('Tricycle Area Details')),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) =>
            Center(child: Text('Error loading tricycle area: $err')),
        data: (detail) {
          if (detail == null) {
            return const Center(child: Text(AppStrings.noDataYet));
          }

          final zone = detail.zone;
          final places = detail.coveredPlaces;
          final theme = Theme.of(context);

          return Column(
            children: [
              SampleDataBanner(visible: detail.hasSampleData),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      color: theme.colorScheme.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              zone.name,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Description',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(AppStrings.textOrNoData(zone.description)),
                            const SizedBox(height: 12),
                            Text(
                              'Boundary Notes',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(AppStrings.textOrNoData(zone.boundaryNotes)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    MetadataCard(
                      source: zone.source,
                      lastVerified: zone.lastVerified,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Covered Places (${places.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (places.isEmpty)
                      Card(
                        color: theme.colorScheme.surfaceContainerLow,
                        child: const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(AppStrings.noDataYet),
                        ),
                      )
                    else
                      ...places.map(
                        (place) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            color: theme.colorScheme.surfaceContainerLow,
                            child: ListTile(
                              leading: const Icon(Icons.place_outlined),
                              title: Text(place.name),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Category: ${AppStrings.textOrNoData(place.category)}',
                                  ),
                                  Text(
                                    'Coordinates: ${AppStrings.formatCoordinates(place.latitude, place.longitude)}',
                                  ),
                                  Text('Verified: ${place.lastVerified}'),
                                ],
                              ),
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
    );
  }
}
