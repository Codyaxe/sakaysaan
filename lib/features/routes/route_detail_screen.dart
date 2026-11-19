import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/widgets/metadata_footer.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'routes_providers.dart';

class RouteDetailScreen extends ConsumerWidget {
  const RouteDetailScreen({
    super.key,
    required this.routeId,
  });

  final String routeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(routeDetailProvider(routeId));

    return Scaffold(
      appBar: AppBar(title: const Text('Jeepney Route Details')),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading route: $err')),
        data: (detail) {
          if (detail == null) {
            return const Center(child: Text(AppStrings.noDataYet));
          }

          final route = detail.route;
          final stops = detail.stops;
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
                            Chip(
                              label: Text(route.code),
                              visualDensity: VisualDensity.compact,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              route.name,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _InfoRow(
                              icon: Icons.trip_origin,
                              label: 'Origin',
                              value: AppStrings.textOrNoData(route.origin),
                            ),
                            const SizedBox(height: 8),
                            _InfoRow(
                              icon: Icons.flag_outlined,
                              label: 'Destination',
                              value: AppStrings.textOrNoData(route.destination),
                            ),
                            const SizedBox(height: 8),
                            _InfoRow(
                              icon: Icons.notes_outlined,
                              label: 'Notes',
                              value: AppStrings.textOrNoData(route.notes),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    MetadataCard(
                      source: route.source,
                      lastVerified: route.lastVerified,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Ordered Stops (${stops.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (stops.isEmpty)
                      Card(
                        color: theme.colorScheme.surfaceContainerLow,
                        child: const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(AppStrings.noDataYet),
                        ),
                      )
                    else
                      ...stops.map(
                        (stop) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            color: theme.colorScheme.surfaceContainerLow,
                            child: ListTile(
                              leading: CircleAvatar(
                                radius: 16,
                                child: Text('${stop.stopOrder}'),
                              ),
                              title: Text(stop.stopName),
                              subtitle: Text(
                                'Coordinates: ${AppStrings.formatCoordinates(stop.latitude, stop.longitude)}',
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: theme.textTheme.bodyMedium,
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
