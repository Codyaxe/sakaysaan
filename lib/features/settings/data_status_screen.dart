import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/sample_data_banner.dart';

class DataStatusScreen extends ConsumerWidget {
  const DataStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(dataStatusProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Data Status')),
      body: statusAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading data status: $err')),
        data: (summary) {
          return Column(
            children: [
              SampleDataBanner(visible: summary.hasSampleData),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      color: theme.colorScheme.surfaceContainerLow,
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.tag),
                            title: const Text('Data version'),
                            trailing: Text(
                              AppStrings.textOrNoData(summary.dataVersion),
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.route_outlined),
                            title: const Text('Routes with zero stops'),
                            trailing: Text(
                              '${summary.routesWithZeroStops}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.location_off_outlined),
                            title: const Text('Places lacking coordinates'),
                            trailing: Text(
                              '${summary.placesLackingCoordinates}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.history),
                            title: const Text('Oldest last_verified date'),
                            trailing: Text(
                              AppStrings.textOrNoData(
                                summary.oldestLastVerified,
                              ),
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Record Counts per Table',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      color: theme.colorScheme.surfaceContainerLow,
                      child: Column(
                        children: [
                          for (final entry
                              in summary.tableCounts.entries.indexed) ...[
                            if (entry.$1 > 0) const Divider(height: 1),
                            ListTile(
                              title: Text(entry.$2.key),
                              trailing: Text(
                                '${entry.$2.value}',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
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
