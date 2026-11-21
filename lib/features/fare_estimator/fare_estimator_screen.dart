import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final inputBg = isDark ? AppColors.darkBackground : AppColors.background;
    final strokeColor = isDark ? AppColors.darkStroke : AppColors.stroke;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;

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
                padding: const EdgeInsets.fromLTRB(30, 14, 30, 28),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Trip Endpoints',
                          style: TextStyle(
                            fontSize: 18,
                            height: 24 / 18,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _PlaceDropdownField(
                          label: 'Origin place',
                          icon: Icons.trip_origin,
                          iconColor: AppColors.accent,
                          value: selection.originId,
                          places: places,
                          backgroundColor: inputBg,
                          borderColor: strokeColor,
                          textColor: textColor,
                          dimmerColor: dimmerColor,
                          onChanged: (value) => ref
                              .read(fareEstimatorSelectionProvider.notifier)
                              .setOrigin(value),
                        ),
                        const SizedBox(height: 6),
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
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primary,
                            ),
                            icon: const Icon(Icons.swap_vert, size: 18),
                            label: const Text(
                              'Swap',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        _PlaceDropdownField(
                          label: 'Destination place',
                          icon: Icons.flag_outlined,
                          iconColor: AppColors.primary,
                          value: selection.destinationId,
                          places: places,
                          backgroundColor: inputBg,
                          borderColor: strokeColor,
                          textColor: textColor,
                          dimmerColor: dimmerColor,
                          onChanged: (value) => ref
                              .read(fareEstimatorSelectionProvider.notifier)
                              .setDestination(value),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Mode of Transport',
                          style: TextStyle(
                            fontSize: 14,
                            height: 20 / 14,
                            fontWeight: FontWeight.w600,
                            color: dimmerColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _EstimatorPillOption(
                                label: 'Jeepney',
                                icon: Icons.directions_bus_outlined,
                                selected:
                                    selection.mode == TransportMode.jeepney,
                                onTap: () => ref
                                    .read(
                                      fareEstimatorSelectionProvider.notifier,
                                    )
                                    .setMode(TransportMode.jeepney),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _EstimatorPillOption(
                                label: 'Tricycle',
                                icon: Icons.electric_rickshaw,
                                selected:
                                    selection.mode == TransportMode.tricycle,
                                onTap: () => ref
                                    .read(
                                      fareEstimatorSelectionProvider.notifier,
                                    )
                                    .setMode(TransportMode.tricycle),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Passenger Type',
                          style: TextStyle(
                            fontSize: 14,
                            height: 20 / 14,
                            fontWeight: FontWeight.w600,
                            color: dimmerColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _EstimatorPillOption(
                                label: 'Regular',
                                icon: Icons.person_outline,
                                selected: selection.passengerType ==
                                    PassengerType.regular,
                                usePrimaryAccent: true,
                                onTap: () => ref
                                    .read(
                                      fareEstimatorSelectionProvider.notifier,
                                    )
                                    .setPassengerType(PassengerType.regular),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _EstimatorPillOption(
                                label: 'Discounted',
                                icon: Icons.discount_outlined,
                                selected: selection.passengerType ==
                                    PassengerType.discounted,
                                usePrimaryAccent: true,
                                onTap: () => ref
                                    .read(
                                      fareEstimatorSelectionProvider.notifier,
                                    )
                                    .setPassengerType(PassengerType.discounted),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  estimateAsync.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (err, _) => Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'Error estimating fare: $err',
                        style: TextStyle(color: textColor),
                      ),
                    ),
                    data: (result) {
                      if (result == null) {
                        return Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            'Select both origin and destination places to calculate fare and travel time.',
                            style: TextStyle(
                              fontSize: 15,
                              height: 20 / 15,
                              fontWeight: FontWeight.w500,
                              color: dimmerColor,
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

class _PlaceDropdownField extends StatelessWidget {
  const _PlaceDropdownField({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.places,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
    required this.dimmerColor,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final Color iconColor;
  final String? value;
  final List<Place> places;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;
  final Color dimmerColor;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: dimmerColor,
          ),
          prefixIcon: Icon(icon, color: iconColor, size: 20),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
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
        onChanged: onChanged,
      ),
    );
  }
}

class _EstimatorPillOption extends StatelessWidget {
  const _EstimatorPillOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.usePrimaryAccent = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool usePrimaryAccent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bg;
    final Color fg;

    if (usePrimaryAccent) {
      bg = selected
          ? AppColors.primary
          : (isDark ? AppColors.darkBackground : AppColors.background);
      fg = selected
          ? Colors.white
          : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary);
    } else {
      bg = selected ? AppColors.accent : AppColors.accentSurface;
      fg = selected ? Colors.white : AppColors.accent;
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(21),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstimateResultCards extends StatelessWidget {
  const _EstimateResultCards({required this.result});

  final FareEstimateResult result;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;
    final distance = result.distanceResult;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Estimated Fare Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Estimated Fare',
                style: TextStyle(
                  fontSize: 14,
                  height: 20 / 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 4),
              if (result.fare != null) ...[
                Text(
                  AppStrings.formatFare(result.fare),
                  style: const TextStyle(
                    fontSize: 32,
                    height: 40 / 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.32,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  result.pricingSource == FarePricingSource.fixedFare
                      ? 'Pricing basis: Fixed fare'
                      : 'Pricing basis: Fare rule',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                if (result.appliedDiscountPct != null &&
                    result.baseFareBeforeDiscount != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Discount applied: ${result.appliedDiscountPct!.toStringAsFixed(0)}% '
                      '(base ${AppStrings.formatFare(result.baseFareBeforeDiscount)})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (result.discountNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      result.discountNote!,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Source: ${AppStrings.textOrNoData(result.fareSource)} • '
                  'Verified: ${AppStrings.textOrNoData(result.fareLastVerified)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                ),
              ] else
                Text(
                  result.fareMessage ?? AppStrings.noFareData,
                  style: const TextStyle(
                    fontSize: 20,
                    height: 28 / 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Distance Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.straighten_rounded,
                size: 28,
                color: AppColors.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Distance',
                      style: TextStyle(
                        fontSize: 18,
                        height: 24 / 18,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      distance != null
                          ? '${distance.distanceKm.toStringAsFixed(2)} km (${distance.label})'
                          : AppStrings.noDataYet,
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
        const SizedBox(height: 10),
        // Travel Time Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.schedule_outlined,
                size: 28,
                color: AppColors.accent,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estimated Travel Time',
                      style: TextStyle(
                        fontSize: 18,
                        height: 24 / 18,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (result.travelTimeMinutes != null) ...[
                      Text(
                        '${AppStrings.formatDurationMinutes(result.travelTimeMinutes!)}'
                        '${distance != null ? ' (${distance.label})' : ''}',
                        style: const TextStyle(
                          fontSize: 15,
                          height: 20 / 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Source: ${AppStrings.textOrNoData(result.travelTimeSource)} • '
                        'Verified: ${AppStrings.textOrNoData(result.travelTimeLastVerified)}',
                        style: TextStyle(
                          fontSize: 13,
                          height: 18 / 13,
                          fontWeight: FontWeight.w500,
                          color: dimmerColor,
                        ),
                      ),
                    ] else
                      Text(
                        result.travelTimeMessage ?? AppStrings.noTravelTimeData,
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
      ],
    );
  }
}
