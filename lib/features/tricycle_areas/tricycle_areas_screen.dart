import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'tricycle_areas_providers.dart';
import 'tricycle_zone_detail_screen.dart';

class TricycleAreasScreen extends ConsumerStatefulWidget {
  const TricycleAreasScreen({super.key});

  @override
  ConsumerState<TricycleAreasScreen> createState() =>
      _TricycleAreasScreenState();
}

class _TricycleAreasScreenState extends ConsumerState<TricycleAreasScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zonesAsync = ref.watch(tricycleZonesProvider);
    final query = ref.watch(tricycleSearchQueryProvider);

    return zonesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Failed to load tricycle areas: $err'),
        ),
      ),
      data: (zones) {
        final hasSample = zones.any((z) => z.isSample);
        return Column(
          children: [
            SampleDataBanner(visible: hasSample),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => ref
                    .read(tricycleSearchQueryProvider.notifier)
                    .setQuery(value),
                decoration: InputDecoration(
                  hintText: 'Search tricycle zones',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(tricycleSearchQueryProvider.notifier)
                                .setQuery('');
                          },
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: zones.isEmpty
                  ? Center(
                      child: Text(
                        query.isEmpty
                            ? AppStrings.noDataYet
                            : 'No matching tricycle zones found.',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: zones.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final zone = zones[index];
                        final theme = Theme.of(context);
                        return Card(
                          color: theme.colorScheme.surfaceContainerLow,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onSecondaryContainer,
                              child: const Icon(Icons.electric_rickshaw),
                            ),
                            title: Text(
                              zone.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    AppStrings.textOrNoData(zone.description),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Verified: ${zone.lastVerified}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      TricycleZoneDetailScreen(zoneId: zone.id),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
