import '../models/data_models.dart';
import 'distance_service.dart';

enum FarePricingSource {
  fixedFare,
  fareRule,
  none,
}

class FareEstimateResult {
  const FareEstimateResult({
    required this.pricingSource,
    required this.fare,
    required this.baseFareBeforeDiscount,
    required this.appliedDiscountPct,
    required this.fareMessage,
    required this.fareSource,
    required this.fareLastVerified,
    required this.distanceResult,
    required this.travelTimeMinutes,
    required this.travelTimeMessage,
    required this.travelTimeSource,
    required this.travelTimeLastVerified,
    required this.usedSampleData,
    this.discountNote,
    this.maxFare,
    this.maxBaseFareBeforeDiscount,
    this.confidence,
    this.serviceLabel,
    this.sourceUrl,
  });

  final FarePricingSource pricingSource;
  final double? fare;
  final double? maxFare;
  final double? baseFareBeforeDiscount;
  final double? maxBaseFareBeforeDiscount;
  final double? appliedDiscountPct;
  final String? fareMessage;
  final String? fareSource;
  final String? fareLastVerified;
  final DistanceResult? distanceResult;
  final double? travelTimeMinutes;
  final String? travelTimeMessage;
  final String? travelTimeSource;
  final String? travelTimeLastVerified;
  final bool usedSampleData;
  final String? discountNote;
  final FareConfidence? confidence;
  final String? serviceLabel;
  final String? sourceUrl;

  bool get isRange =>
      fare != null && maxFare != null && (maxFare! - fare!).abs() > 0.01;
}

class FareCalculator {
  const FareCalculator();

  static const String noFareDataMessage = 'No fare data for this trip';
  static const String noTravelTimeDataMessage = 'No travel time data';

  /// Official Jeepney fare matrix:
  /// - First 4 km: ₱14.00 regular (₱11.20 with 20% discount)
  /// - Succeeding km: ₱2.00/km regular (₱1.60/km with 20% discount)
  static const FareRule defaultJeepneyRule = FareRule(
    id: 'default_jeepney_matrix',
    mode: TransportMode.jeepney,
    fareType: FareType.distanceBased,
    baseFare: 14.0,
    baseDistanceKm: 4.0,
    perAdditionalKm: 2.0,
    discountPct: 20.0,
    effectiveDate: '2026-01-01',
    source: 'LTFRB Jeepney Fare Matrix',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  static const FareRule defaultTricycleRule = FareRule(
    id: 'default_tricycle_matrix',
    mode: TransportMode.tricycle,
    fareType: FareType.distanceBased,
    baseFare: 20.0,
    baseDistanceKm: 2.0,
    perAdditionalKm: 5.0,
    discountPct: 20.0,
    effectiveDate: '2026-01-01',
    source: 'Sample Tricycle Fare Matrix',
    lastVerified: '2026-01-01',
    isSample: true,
  );

  FareEstimateResult estimate({
    required Place origin,
    required Place destination,
    required TransportMode mode,
    required PassengerType passengerType,
    required DistanceResult? distanceResult,
    required FixedFare? matchingFixedFare,
    required FareRule? activeFareRule,
    required TravelTimeRule? travelTimeRule,
  }) {
    var usedSampleData = origin.isSample || destination.isSample;

    FarePricingSource pricingSource = FarePricingSource.none;
    double? fare;
    double? maxFare;
    double? baseFareBeforeDiscount;
    double? maxBaseFareBeforeDiscount;
    double? appliedDiscountPct;
    String? fareMessage;
    String? fareSource;
    String? fareLastVerified;
    String? discountNote;
    FareConfidence? confidence;
    String? serviceLabel;
    String? sourceUrl;

    // Order of precedence:
    // (a) matching row in fixed_fares
    // (b) fare_rules by distance (or flat rule, optionally as a min-max range)
    // (c) otherwise show "No fare data for this trip"
    if (matchingFixedFare != null) {
      usedSampleData = usedSampleData || matchingFixedFare.isSample;
      pricingSource = FarePricingSource.fixedFare;
      baseFareBeforeDiscount = matchingFixedFare.fare;
      fare = matchingFixedFare.fare;
      fareSource = matchingFixedFare.source;
      fareLastVerified = matchingFixedFare.lastVerified;
      confidence = matchingFixedFare.isSample
          ? FareConfidence.estimated
          : FareConfidence.operatorPublished;
      if (passengerType == PassengerType.discounted) {
        discountNote =
            'Fixed fare record has no discount percentage; showing listed fixed fare.';
      }
    } else if (activeFareRule != null) {
      double? rawFare;
      double? rawMaxFare;
      if (activeFareRule.fareType == FareType.flat) {
        rawFare = activeFareRule.baseFare;
        if (activeFareRule.maxBaseFare != null &&
            activeFareRule.maxBaseFare! > rawFare) {
          rawMaxFare = activeFareRule.maxBaseFare;
        }
      } else if (activeFareRule.fareType == FareType.distanceBased) {
        if (distanceResult != null &&
            activeFareRule.baseDistanceKm != null &&
            activeFareRule.perAdditionalKm != null) {
          final distanceKm = distanceResult.distanceKm;
          final baseDist = activeFareRule.baseDistanceKm!;
          final additionalKm = distanceKm <= baseDist ? 0.0 : distanceKm - baseDist;
          rawFare = activeFareRule.baseFare +
              (additionalKm * activeFareRule.perAdditionalKm!);
          if (activeFareRule.isRange) {
            final upperBase =
                activeFareRule.maxBaseFare ?? activeFareRule.baseFare;
            final upperPerKm =
                activeFareRule.maxPerAdditionalKm ??
                activeFareRule.perAdditionalKm!;
            rawMaxFare = upperBase + (additionalKm * upperPerKm);
          }
        }
      }

      if (rawFare != null) {
        usedSampleData = usedSampleData || activeFareRule.isSample;
        pricingSource = FarePricingSource.fareRule;
        baseFareBeforeDiscount = rawFare;
        maxBaseFareBeforeDiscount = rawMaxFare;
        fareSource = activeFareRule.source;
        fareLastVerified = activeFareRule.lastVerified;
        confidence = activeFareRule.confidence;
        serviceLabel = activeFareRule.serviceLabel;
        sourceUrl = activeFareRule.sourceUrl;

        if (passengerType == PassengerType.discounted &&
            activeFareRule.discountPct != null) {
          appliedDiscountPct = activeFareRule.discountPct;
          final factor = 1.0 - (appliedDiscountPct! / 100.0);
          fare = rawFare * factor;
          if (rawMaxFare != null) {
            maxFare = rawMaxFare * factor;
          }
        } else {
          fare = rawFare;
          maxFare = rawMaxFare;
          if (passengerType == PassengerType.discounted &&
              activeFareRule.discountPct == null) {
            discountNote = 'No discount percentage in fare rule.';
          }
        }
      } else {
        fareMessage = noFareDataMessage;
      }
    } else {
      fareMessage = noFareDataMessage;
    }

    // Travel time = distance / avg_speed_kmh from travel_time_rules
    double? travelTimeMinutes;
    String? travelTimeMessage;
    String? travelTimeSource;
    String? travelTimeLastVerified;

    if (travelTimeRule != null && distanceResult != null) {
      usedSampleData = usedSampleData || travelTimeRule.isSample;
      travelTimeMinutes =
          (distanceResult.distanceKm / travelTimeRule.avgSpeedKmh) * 60.0;
      travelTimeSource = travelTimeRule.source;
      travelTimeLastVerified = travelTimeRule.lastVerified;
    } else {
      travelTimeMessage = noTravelTimeDataMessage;
    }

    return FareEstimateResult(
      pricingSource: pricingSource,
      fare: fare,
      maxFare: maxFare,
      baseFareBeforeDiscount: baseFareBeforeDiscount,
      maxBaseFareBeforeDiscount: maxBaseFareBeforeDiscount,
      appliedDiscountPct: appliedDiscountPct,
      fareMessage: fareMessage,
      fareSource: fareSource,
      fareLastVerified: fareLastVerified,
      distanceResult: distanceResult,
      travelTimeMinutes: travelTimeMinutes,
      travelTimeMessage: travelTimeMessage,
      travelTimeSource: travelTimeSource,
      travelTimeLastVerified: travelTimeLastVerified,
      usedSampleData: usedSampleData,
      discountNote: discountNote,
      confidence: confidence,
      serviceLabel: serviceLabel,
      sourceUrl: sourceUrl,
    );
  }
}
