import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'alerts_providers.dart';

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(fareHistoryProvider);
    final subscriptionAsync = ref.watch(fareUpdatesSubscriptionProvider);
    final notificationService = ref.watch(notificationServiceProvider);
    final theme = Theme.of(context);

    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Failed to load alerts: $err')),
      data: (items) {
        final hasSample = items.any((item) => item.isSample);
        return Column(
          children: [
            SampleDataBanner(visible: hasSample),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: theme.colorScheme.surfaceContainerLow,
                    child: SwitchListTile(
                      secondary: const Icon(Icons.notifications_active_outlined),
                      title: const Text('Fare update notifications'),
                      subtitle: Text(notificationService.statusLabel),
                      value: subscriptionAsync.value ?? false,
                      onChanged: (value) => ref
                          .read(fareUpdatesSubscriptionProvider.notifier)
                          .toggle(value),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Fare History (Newest First)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Card(
                      color: theme.colorScheme.surfaceContainerLow,
                      child: const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(AppStrings.noDataYet),
                      ),
                    )
                  else
                    ...items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          color: theme.colorScheme.surfaceContainerLow,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Chip(
                                      label: Text(item.mode.label),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    const Spacer(),
                                    Text(
                                      'Effective: ${item.effectiveDate}',
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${AppStrings.formatFare(item.oldFare)} → '
                                  '${AppStrings.formatFare(item.newFare)}',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(item.announcementText),
                                const SizedBox(height: 8),
                                Text(
                                  'Source: ${AppStrings.textOrNoData(item.source)} • '
                                  'Verified: ${AppStrings.textOrNoData(item.lastVerified)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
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
    );
  }
}
