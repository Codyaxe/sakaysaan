import 'package:flutter_test/flutter_test.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/fare_calculator.dart';

void main() {
  const calculator = FareCalculator();

  const placeWithCoordsA = Place(
    id: 'p1',
    name: 'Place A',
    category: 'test',
    latitude: 0.1,
    longitude: 0.1,
    source: 'test_source',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const placeWithCoordsB = Place(
    id: 'p2',
    name: 'Place B',
    category: 'test',
    latitude: 0.14,
    longitude: 0.14,
    source: 'test_source',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const placeWithoutCoords = Place(
    id: 'p3',
    name: 'Place C',
    category: null,
    latitude: null,
    longitude: null,
    source: 'test_source',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const distanceRule = FareRule(
    id: 'fr1',
    mode: TransportMode.jeepney,
    fareType: FareType.distanceBased,
    baseFare: 10.0,
    baseDistanceKm: 4.0,
    perAdditionalKm: 2.0,
    discountPct: 20.0,
    effectiveDate: '2026-01-01',
    source: 'test_source',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const fixedFare = FixedFare(
    id: 'ff1',
    mode: TransportMode.jeepney,
    originPlaceId: 'p1',
    destinationPlaceId: 'p2',
    fare: 25.0,
    source: 'fixed_source',
    lastVerified: '2026-02-01',
    isSample: false,
  );

  const travelTimeRule = TravelTimeRule(
    id: 'tt1',
    mode: TransportMode.jeepney,
    avgSpeedKmh: 20.0,
    notes: null,
    source: 'speed_source',
    lastVerified: '2026-01-10',
    isSample: false,
  );

  group('FareCalculator', () {
    test('fixed fare wins over fare rules (order of precedence)', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 6.0,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: fixedFare,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      expect(result.pricingSource, FarePricingSource.fixedFare);
      expect(result.fare, 25.0);
      expect(result.fareSource, 'fixed_source');
      expect(result.fareLastVerified, '2026-02-01');
    });

    test('trip within base distance charges base_fare only', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 2.5,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      expect(result.pricingSource, FarePricingSource.fareRule);
      expect(result.fare, 10.0);
      expect(result.appliedDiscountPct, isNull);
    });

    test('trip beyond base distance adds per_additional_km', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 6.5,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      // base 10 + (6.5 - 4.0) * 2.0 = 15.0
      expect(result.pricingSource, FarePricingSource.fareRule);
      expect(result.fare, closeTo(15.0, 0.0001));
    });

    test('discounted passenger applies discount_pct when non-null', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.discounted,
        distanceResult: const DistanceResult(
          distanceKm: 6.5,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      // raw 15.0, 20% discount => 12.0
      expect(result.baseFareBeforeDiscount, closeTo(15.0, 0.0001));
      expect(result.appliedDiscountPct, 20.0);
      expect(result.fare, closeTo(12.0, 0.0001));
    });

    test('regular passenger never gets discount_pct', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 3.0,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      expect(result.appliedDiscountPct, isNull);
      expect(result.fare, 10.0);
    });

    test('discounted passenger does not invent discount when discount_pct is null', () {
      const ruleWithoutDiscount = FareRule(
        id: 'fr2',
        mode: TransportMode.tricycle,
        fareType: FareType.flat,
        baseFare: 30.0,
        baseDistanceKm: null,
        perAdditionalKm: null,
        discountPct: null,
        effectiveDate: '2026-01-01',
        source: 'test_source',
        lastVerified: '2026-01-01',
        isSample: false,
      );

      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.tricycle,
        passengerType: PassengerType.discounted,
        distanceResult: null,
        matchingFixedFare: null,
        activeFareRule: ruleWithoutDiscount,
        travelTimeRule: null,
      );

      expect(result.pricingSource, FarePricingSource.fareRule);
      expect(result.appliedDiscountPct, isNull);
      expect(result.fare, 30.0);
    });

    test('missing fixed fare and fare rule returns "No fare data for this trip"', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.tricycle,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 3.0,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: null,
        travelTimeRule: null,
      );

      expect(result.pricingSource, FarePricingSource.none);
      expect(result.fare, isNull);
      expect(result.fareMessage, 'No fare data for this trip');
      expect(result.travelTimeMinutes, isNull);
      expect(result.travelTimeMessage, 'No travel time data');
    });

    test('distance-based rule with missing coordinates returns missing-data messages', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithoutCoords,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: null,
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      expect(result.pricingSource, FarePricingSource.none);
      expect(result.fare, isNull);
      expect(result.fareMessage, 'No fare data for this trip');
      expect(result.travelTimeMinutes, isNull);
      expect(result.travelTimeMessage, 'No travel time data');
    });

    test('computes travel time from distance and avg_speed_kmh', () {
      final result = calculator.estimate(
        origin: placeWithCoordsA,
        destination: placeWithCoordsB,
        mode: TransportMode.jeepney,
        passengerType: PassengerType.regular,
        distanceResult: const DistanceResult(
          distanceKm: 10.0,
          label: 'straight-line estimate',
          isStraightLineEstimate: true,
        ),
        matchingFixedFare: null,
        activeFareRule: distanceRule,
        travelTimeRule: travelTimeRule,
      );

      // 10 km / 20 km/h = 0.5 hr = 30 min
      expect(result.travelTimeMinutes, closeTo(30.0, 0.0001));
      expect(result.travelTimeMessage, isNull);
    });
  });

  group('HaversineDistanceService', () {
    const service = HaversineDistanceService();

    test('returns straight-line estimate label when coordinates exist', () async {
      final result = await service.getDistance(
        placeWithCoordsA,
        placeWithCoordsB,
      );

      expect(result, isNotNull);
      expect(result!.label, 'straight-line estimate');
      expect(result.isStraightLineEstimate, isTrue);
      expect(result.distanceKm, greaterThan(6.0));
      expect(result.distanceKm, lessThan(6.5));
    });

    test('returns null when either place lacks coordinates', () async {
      final result = await service.getDistance(
        placeWithCoordsA,
        placeWithoutCoords,
      );

      expect(result, isNull);
    });
  });
}
