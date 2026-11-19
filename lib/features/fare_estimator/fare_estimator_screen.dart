import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/fare_calculator.dart';
import 'fare_estimator_providers.dart';

class FareEstimatorScreen extends ConsumerWidget {
  const FareEstimatorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placesAsync = ref.watch(placesProvider);
    final selection = ref.watch(fareEstimatorSelectionProvider);
    final estimateAsync = ref.watch(fareEstimateProvider);
    final theme = Theme.of(context);

    return placesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Failed to load places: $err')),
      data: (places) {
        if (places.isEmpty) {
          return const Center(child: Text(AppStrings.noDataYet));
        }

        final estimateHasSample = estimateAsync.value?.usedSampleData ?? false;
        final placesHaveSample = places.any((p) => p.isSample);
        final showSampleBanner = placesHaveSample || estimateHasSample;

        return Column(
          children: [
            SampleDataBanner(visible: showSampleBanner),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: theme.colorScheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<String>(
                            initialValue: selection.originId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Origin place',
                              prefixIcon: Icon(Icons.trip_origin),
                            ),
                            items: places
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p.id,
                                    child: Text(
                                      p.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => ref
                                .read(fareEstimatorSelectionProvider.notifier)
                                .setOrigin(value),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: selection.originId != null ||
                                      selection.destinationId != null
                                  ? () => ref
                                      .read(
                                        fareEstimatorSelectionProvider.notifier,
                                      )
                                      .swap()
                                  : null,
                              icon: const Icon(Icons.swap_vert),
                              label: const Text('Swap'),
                            ),
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: selection.destinationId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Destination place',
                              prefixIcon: Icon(Icons.flag_outlined),
                            ),
                            items: places
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p.id,
                                    child: Text(
                                      p.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => ref
                                .read(fareEstimatorSelectionProvider.notifier)
                                .setDestination(value),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Mode of Transport',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          SegmentedButton<TransportMode>(
                            segments: const [
                              ButtonSegment(
                                value: TransportMode.jeepney,
                                label: Text('Jeepney'),
                                icon: Icon(Icons.directions_bus_outlined),
                              ),
                              ButtonSegment(
                                value: TransportMode.tricycle,
                                label: Text('Tricycle'),
                                icon: Icon(Icons.electric_rickshaw),
                              ),
                            ],
                            selected: {selection.mode},
                            onSelectionChanged: (values) => ref
                                .read(fareEstimatorSelectionProvider.notifier)
                                .setMode(values.first),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Passenger Type',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          SegmentedButton<PassengerType>(
                            segments: const [
                              ButtonSegment(
                                value: PassengerType.regular,
                                label: Text('Regular'),
                                icon: Icon(Icons.person_outline),
                              ),
                              ButtonSegment(
                                value: PassengerType.discounted,
                                label: Text('Discounted'),
                                icon: Icon(Icons.discount_outlined),
                              ),
                            ],
                            selected: {selection.passengerType},
                            onSelectionChanged: (values) => ref
                                .read(fareEstimatorSelectionProvider.notifier)
                                .setPassengerType(values.first),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  estimateAsync.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (err, _) => Card(
                      color: theme.colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Error estimating fare: $err'),
                      ),
                    ),
                    data: (result) {
                      if (result == null) {
                        return Card(
                          color: theme.colorScheme.surfaceContainerLow,
                          child: const Padding(
                            padding: EdgeInsets.all(20),
                            child: Text(
                              'Select both origin and destination places to calculate fare and travel time.',
                            ),
                          ),
                        );
                      }
                      return _EstimateResultCards(result: result);
                    },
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

class _EstimateResultCards extends StatelessWidget {
  const _EstimateResultCards({required this.result});

  final FareEstimateResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final distance = result.distanceResult;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Estimated Fare Card
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estimated Fare',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 6),
                if (result.fare != null) ...[
                  Text(
                    AppStrings.formatFare(result.fare),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    result.pricingSource == FarePricingSource.fixedFare
                        ? 'Pricing basis: Fixed fare'
                        : 'Pricing basis: Fare rule',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  if (result.appliedDiscountPct != null &&
                      result.baseFareBeforeDiscount != null)
                    Text(
                      'Discount applied: ${result.appliedDiscountPct!.toStringAsFixed(0)}% '
                      '(base ${AppStrings.formatFare(result.baseFareBeforeDiscount)})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  if (result.discountNote != null)
                    Text(
                      result.discountNote!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'Source: ${AppStrings.textOrNoData(result.fareSource)} • '
                    'Verified: ${AppStrings.textOrNoData(result.fareLastVerified)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ] else
                  Text(
                    result.fareMessage ?? AppStrings.noFareData,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Distance Card
        Card(
          color: theme.colorScheme.surfaceContainerLow,
          child: ListTile(
            leading: const Icon(Icons.straighten),
            title: const Text('Distance'),
            subtitle: distance != null
                ? Text(
                    '${distance.distanceKm.toStringAsFixed(2)} km (${distance.label})',
                  )
                : const Text(AppStrings.noDataYet),
          ),
        ),
        const SizedBox(height: 12),
        // Travel Time Card
        Card(
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Estimated Travel Time',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          if (result.travelTimeMinutes != null) ...[
                            Text(
                              '${AppStrings.formatDurationMinutes(result.travelTimeMinutes!)}'
                              '${distance != null ? ' (${distance.label})' : ''}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Source: ${AppStrings.textOrNoData(result.travelTimeSource)} • '
                              'Verified: ${AppStrings.textOrNoData(result.travelTimeLastVerified)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ] else
                            Text(
                              result.travelTimeMessage ??
                                  AppStrings.noTravelTimeData,
                              style: theme.textTheme.bodyMedium,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
