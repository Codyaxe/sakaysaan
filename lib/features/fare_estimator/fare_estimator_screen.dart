import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/fare_calculator.dart';
import '../explore/explore_providers.dart';
import 'fare_estimator_providers.dart';

class FareEstimatorScreen extends ConsumerWidget {
  const FareEstimatorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placesAsync = ref.watch(placesProvider);
    final selection = ref.watch(fareEstimatorSelectionProvider);
    final estimateAsync = ref.watch(fareEstimateProvider);
    final visibleBounds = ref.watch(
      exploreUiProvider.select((s) => s.visibleMapBounds),
    );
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
                        _PlacePickerField(
                          label: 'Origin place',
                          icon: Icons.trip_origin,
                          iconColor: AppColors.accent,
                          value: selection.originId,
                          places: places,
                          viewportBounds: visibleBounds ??
                              (places.length > 60
                                  ? defaultExploreViewportBounds
                                  : null),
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
                        _PlacePickerField(
                          label: 'Destination place',
                          icon: Icons.flag_outlined,
                          iconColor: AppColors.primary,
                          value: selection.destinationId,
                          places: places,
                          viewportBounds: visibleBounds ??
                              (places.length > 60
                                  ? defaultExploreViewportBounds
                                  : null),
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
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final mode in TransportMode.values)
                              _VehicleModePill(
                                mode: mode,
                                selected: selection.mode == mode,
                                onTap: () => ref
                                    .read(
                                      fareEstimatorSelectionProvider.notifier,
                                    )
                                    .setMode(mode),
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

class _PlacePickerField extends StatelessWidget {
  const _PlacePickerField({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.places,
    required this.viewportBounds,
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
  final BoundingBox? viewportBounds;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;
  final Color dimmerColor;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedPlace = value == null
        ? null
        : places.where((p) => p.id == value).firstOrNull;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () async {
        final chosenId = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _PlacePickerSheet(
            title: label,
            places: places,
            viewportBounds: viewportBounds,
            selectedId: value,
          ),
        );
        if (chosenId != null) {
          onChanged(chosenId);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: dimmerColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    selectedPlace?.name ?? 'Select $label',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: selectedPlace != null ? textColor : dimmerColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.search_rounded, color: dimmerColor, size: 20),
          ],
        ),
      ),
    );
  }
}

class _PlacePickerSheet extends StatefulWidget {
  const _PlacePickerSheet({
    required this.title,
    required this.places,
    required this.viewportBounds,
    required this.selectedId,
  });

  final String title;
  final List<Place> places;
  final BoundingBox? viewportBounds;
  final String? selectedId;

  @override
  State<_PlacePickerSheet> createState() => _PlacePickerSheetState();
}

class _PlacePickerSheetState extends State<_PlacePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final bounds = widget.viewportBounds;
    final inView = <Place>[];
    final others = <Place>[];
    for (final p in widget.places) {
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !(p.category?.toLowerCase().contains(q) ?? false)) {
        continue;
      }
      final isInside =
          bounds != null &&
          p.hasCoordinates &&
          bounds.contains(p.latitude!, p.longitude!);
      if (isInside || bounds == null) {
        inView.add(p);
      } else {
        others.add(p);
      }
    }
    final ordered = [...inView, ...others].take(60).toList(growable: false);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search, size: 20),
                      hintText: 'Search landmark or municipality',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ordered.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('No matching places found.')),
                    )
                  : ListView.builder(
                      itemCount: ordered.length,
                      itemBuilder: (ctx, i) {
                        final p = ordered[i];
                        final isInside =
                            bounds != null &&
                            p.hasCoordinates &&
                            bounds.contains(p.latitude!, p.longitude!);
                        return ListTile(
                          leading: Icon(
                            isInside
                                ? Icons.my_location_outlined
                                : Icons.place_outlined,
                            color: isInside ? AppColors.primary : null,
                          ),
                          title: Text(p.name),
                          subtitle: p.category != null
                              ? Text(p.category!)
                              : null,
                          trailing: p.id == widget.selectedId
                              ? const Icon(
                                  Icons.check,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () => Navigator.pop(ctx, p.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VehicleModePill extends StatelessWidget {
  const _VehicleModePill({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final TransportMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = styleForTransportMode(mode);
    final bg = selected
        ? style.color
        : (isDark ? AppColors.darkBackground : AppColors.background);
    final fg = selected
        ? Colors.white
        : (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? style.color
                  : (isDark ? AppColors.darkStroke : AppColors.stroke),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VehicleTypeLogo(mode: mode, size: 22, showTag: false),
              const SizedBox(width: 6),
              Text(
                mode.label,
                style: TextStyle(
                  fontSize: 13,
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
