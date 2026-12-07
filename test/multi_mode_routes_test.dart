import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/core/theme/app_theme.dart';
import 'package:sakaysaan/core/widgets/vehicle_logo.dart';
import 'package:sakaysaan/data/services/asset_route_geometry_store.dart';
import 'package:sakaysaan/data/services/gemini_assistant_service.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';
import 'package:sakaysaan/domain/services/assistant_tools.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/fare_calculator.dart';
import 'package:sakaysaan/domain/services/trip_planner_service.dart';
import 'package:sakaysaan/features/assistant/assistant_providers.dart';
import 'package:sakaysaan/features/assistant/formatted_chat_text.dart';
import 'package:sakaysaan/features/explore/explore_providers.dart';
import 'package:sakaysaan/features/fare_estimator/fare_estimator_screen.dart';
import 'package:sakaysaan/features/routes/routes_providers.dart';
import 'package:sakaysaan/features/routes/routes_screen.dart';
import 'package:sakaysaan/features/settings/data_status_screen.dart';
import 'package:sakaysaan/features/settings/settings_screen.dart';

class _MultiModeFakeRepository
    implements TransitRepository, FareRuleQueryableRepository {
  _MultiModeFakeRepository(
    this.routes, {
    this.stopsByRouteId = const <String, List<RouteStop>>{},
    this.zones = const <TricycleZone>[],
    this.zonePlaces = const <String, List<Place>>{},
  });

  final List<JeepneyRoute> routes;
  final Map<String, List<RouteStop>> stopsByRouteId;
  final List<TricycleZone> zones;
  final Map<String, List<Place>> zonePlaces;

  static final Map<TransportMode, List<FareRule>> _rulesByMode = {
    TransportMode.jeepney: [
      const FareRule(
        id: 'fare_jeepney_traditional',
        mode: TransportMode.jeepney,
        serviceClass: 'traditional',
        serviceLabel: 'Traditional Jeepney',
        isDefault: true,
        fareType: FareType.distanceBased,
        baseFare: 14.0,
        baseDistanceKm: 4.0,
        perAdditionalKm: 2.0,
        discountPct: 20.0,
        confidence: FareConfidence.official,
        effectiveDate: '2026-09-28',
        source: 'LTFRB Official Fare Matrix',
        lastVerified: '2026-11-25',
        isSample: true,
      ),
      const FareRule(
        id: 'fare_jeepney_modern',
        mode: TransportMode.jeepney,
        serviceClass: 'modern',
        serviceLabel: 'Modern Jeepney',
        isDefault: false,
        fareType: FareType.distanceBased,
        baseFare: 17.0,
        baseDistanceKm: 4.0,
        perAdditionalKm: 2.4,
        discountPct: 20.0,
        confidence: FareConfidence.official,
        effectiveDate: '2026-09-28',
        source: 'LTFRB Official Fare Matrix',
        lastVerified: '2026-11-25',
        isSample: true,
      ),
    ],
    TransportMode.ferry: [
      const FareRule(
        id: 'fare_ferry',
        mode: TransportMode.ferry,
        serviceClass: 'passenger_ferry',
        serviceLabel: 'Ferry / RORO Passenger',
        isDefault: true,
        fareType: FareType.distanceBased,
        baseFare: 120.0,
        maxBaseFare: 220.0,
        baseDistanceKm: 4.0,
        perAdditionalKm: 8.0,
        maxPerAdditionalKm: 12.0,
        discountPct: 20.0,
        confidence: FareConfidence.estimated,
        effectiveDate: '2026-09-28',
        source: 'Estimated Ferry Tariff Range',
        lastVerified: '2026-11-25',
        isSample: true,
      ),
    ],
  };

  static final List<Place> _places = [
    const Place(
      id: 'pl_batangas',
      name: 'Batangas Port',
      category: 'port',
      latitude: 13.754,
      longitude: 121.045,
      source: 'test',
      lastVerified: '2026-01-01',
      isSample: true,
    ),
    const Place(
      id: 'pl_calapan',
      name: 'Calapan Port',
      category: 'port',
      latitude: 13.428,
      longitude: 121.196,
      source: 'test',
      lastVerified: '2026-01-01',
      isSample: true,
    ),
    const Place(
      id: 'pl_manila',
      name: 'PITX Terminal',
      category: 'terminal',
      latitude: 14.510,
      longitude: 120.991,
      source: 'test',
      lastVerified: '2026-01-01',
      isSample: true,
    ),
  ];

  @override
  Future<DataMeta?> getMeta() async => const DataMeta(
    dataVersion: 'test-0.3.0',
    boundingBox: BoundingBox(
      minLat: 4.5,
      maxLat: 21.2,
      minLng: 116.5,
      maxLng: 127.0,
    ),
    source: 'test',
    lastVerified: '2026-01-01',
    isSample: true,
  );

  @override
  Future<List<Place>> getPlaces() async => _places;

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async {
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return routes;
    return routes
        .where(
          (r) =>
              r.code.toLowerCase().contains(q) ||
              r.name.toLowerCase().contains(q) ||
              r.origin.toLowerCase().contains(q) ||
              r.destination.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async {
    return routes.where((r) => r.id == routeId).firstOrNull;
  }

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async =>
      stopsByRouteId[routeId] ?? const [];

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async => zones;

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async =>
      zones.where((z) => z.id == zoneId).firstOrNull;

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async =>
      zonePlaces[zoneId] ?? const [];

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async => null;

  @override
  Future<List<FareRule>> getFareRulesForMode(TransportMode mode) async {
    return _rulesByMode[mode] ?? [await getActiveFareRule(mode) as FareRule];
  }

  @override
  Future<FareRule?> getFareRuleForClass(
    TransportMode mode, {
    String? serviceClass,
  }) async {
    final rules = await getFareRulesForMode(mode);
    if (serviceClass != null) {
      final hit = rules
          .where((r) => r.serviceClass == serviceClass)
          .firstOrNull;
      if (hit != null) return hit;
    }
    return rules.where((r) => r.isDefault).firstOrNull ?? rules.firstOrNull;
  }

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async {
    final existing = _rulesByMode[mode];
    if (existing != null && existing.isNotEmpty) {
      return existing.where((r) => r.isDefault).firstOrNull ?? existing.first;
    }
    return FareRule(
      id: 'rule_${mode.value}',
      mode: mode,
      serviceLabel: mode.label,
      fareType: FareType.distanceBased,
      baseFare: 15.0,
      baseDistanceKm: 4.0,
      perAdditionalKm: 2.5,
      discountPct: 20.0,
      confidence: FareConfidence.estimated,
      effectiveDate: '2026-01-01',
      source: 'test_${mode.value}',
      lastVerified: '2026-01-01',
      isSample: true,
    );
  }

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async {
    return TravelTimeRule(
      id: 'tt_${mode.value}',
      mode: mode,
      avgSpeedKmh: 30.0,
      notes: null,
      source: 'test',
      lastVerified: '2026-01-01',
      isSample: true,
    );
  }

  @override
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async => const [];

  @override
  Future<DataStatusSummary> getDataStatusSummary() async =>
      const DataStatusSummary(
        dataVersion: 'test-0.3.0',
        tableCounts: {},
        routesWithZeroStops: 0,
        placesLackingCoordinates: 0,
        oldestLastVerified: '2026-01-01',
        hasSampleData: true,
      );
}

class _StraightLineDistanceService implements DistanceService {
  const _StraightLineDistanceService();

  @override
  Future<DistanceResult?> getDistance(Place origin, Place destination) async {
    return const DistanceResult(
      distanceKm: 12.0,
      label: 'straight-line estimate',
      isStraightLineEstimate: true,
    );
  }
}

JeepneyRoute _makeRoute({
  required String id,
  required TransportMode mode,
  required double lat,
  required double lng,
}) {
  return JeepneyRoute(
    id: id,
    code: id.toUpperCase(),
    name: '$id Route',
    origin: 'Origin $id',
    destination: 'Dest $id',
    notes: null,
    mode: mode,
    minLat: lat - 0.02,
    maxLat: lat + 0.02,
    minLng: lng - 0.02,
    maxLng: lng + 0.02,
    source: 'test',
    lastVerified: '2026-01-01',
    isSample: true,
  );
}

void main() {
  test('all 11 vehicle modes parse and have unique branding logos', () {
    expect(TransportMode.values, hasLength(11));
    final tags = <String>{};
    final titles = <String>{};
    for (final mode in TransportMode.values) {
      expect(TransportMode.tryParse(mode.value), mode);
      final style = styleForTransportMode(mode);
      tags.add(style.shortTag);
      titles.add(style.routeDirectoryTitle);
    }
    expect(tags, hasLength(11));
    expect(titles, hasLength(11));
  });

  test(
    'viewport route filtering returns only routes where user is looking',
    () async {
      final lipaBus = _makeRoute(
        id: 'bus_lipa',
        mode: TransportMode.bus,
        lat: 13.94,
        lng: 121.16,
      );
      final manilaLrt = _makeRoute(
        id: 'lrt_manila',
        mode: TransportMode.lightRail,
        lat: 14.59,
        lng: 120.98,
      );
      final cebuFerry = _makeRoute(
        id: 'ferry_cebu',
        mode: TransportMode.ferry,
        lat: 10.29,
        lng: 123.90,
      );

      final repo = _MultiModeFakeRepository([lipaBus, manilaLrt, cebuFerry]);
      final container = ProviderContainer(
        overrides: [transitRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      // Looking at Metro Manila -> only Manila LRT should appear
      container
          .read(exploreUiProvider.notifier)
          .setVisibleMapBounds(
            const BoundingBox(
              minLat: 14.45,
              maxLat: 14.72,
              minLng: 120.90,
              maxLng: 121.10,
            ),
          );

      final manilaVisible = await container.read(
        visibleMapRoutesProvider.future,
      );
      expect(manilaVisible.map((r) => r.id), ['lrt_manila']);

      final manilaCounts = await container.read(
        visibleRouteCountsByModeProvider.future,
      );
      expect(manilaCounts[TransportMode.lightRail], 1);
      expect(manilaCounts[TransportMode.bus], 0);
      expect(manilaCounts[TransportMode.ferry], 0);

      // Panning map to Cebu -> only Cebu Ferry appears
      container
          .read(exploreUiProvider.notifier)
          .setVisibleMapBounds(
            const BoundingBox(
              minLat: 10.20,
              maxLat: 10.40,
              minLng: 123.80,
              maxLng: 124.00,
            ),
          );

      final cebuFerryFiltered = await container.read(
        visibleRoutesProvider(TransportMode.ferry).future,
      );
      expect(cebuFerryFiltered.map((r) => r.id), ['ferry_cebu']);
    },
  );

  testWidgets(
    'Settings Locations shows dedicated vehicle directories for all 11 types',
    (tester) async {
      final repo = _MultiModeFakeRepository([
        _makeRoute(
          id: 'bus_lipa',
          mode: TransportMode.bus,
          lat: 13.94,
          lng: 121.16,
        ),
        _makeRoute(
          id: 'ferry_batangas',
          mode: TransportMode.ferry,
          lat: 13.76,
          lng: 121.05,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vehicle Routes'));
      await tester.pumpAndSettle();

      for (final mode in TransportMode.values) {
        final title = styleForTransportMode(mode).routeDirectoryTitle;
        await tester.scrollUntilVisible(
          find.text(title),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text(title), findsOneWidget);
      }
      expect(find.byType(VehicleTypeLogo), findsWidgets);
    },
  );

  testWidgets(
    'FareEstimatorScreen supports all 11 vehicle types and estimates Ferry fare',
    (tester) async {
      final repo = _MultiModeFakeRepository(const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transitRepositoryProvider.overrideWithValue(repo),
            distanceServiceProvider.overrideWithValue(
              const _StraightLineDistanceService(),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: FareEstimatorScreen())),
        ),
      );
      await tester.pumpAndSettle();

      // Pick Origin place
      await tester.tap(find.text('Select Origin place'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batangas Port'));
      await tester.pumpAndSettle();

      // Pick Destination place
      await tester.tap(find.text('Select Destination place'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calapan Port'));
      await tester.pumpAndSettle();

      // Jeepney shows Service Class tiers (Traditional vs Modern) + Official badge
      expect(find.text('Service Class'), findsOneWidget);
      expect(find.text('Traditional Jeepney'), findsOneWidget);
      expect(find.text('Modern Jeepney'), findsOneWidget);
      expect(find.text('Official'), findsWidgets);

      // Switch to Modern Jeepney -> updates estimate (17 + 8*2.40 = 36.20)
      await tester.tap(find.text('Modern Jeepney'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('36.20'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('36.20'), findsOneWidget);

      // Scroll back up to Mode of Transport & select Ferry (horizontal strip)
      await tester.scrollUntilVisible(
        find.text('Mode of Transport'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final modeScrollable = find.byType(Scrollable).at(1);
      await tester.scrollUntilVisible(
        find.text('Ferry'),
        120,
        scrollable: modeScrollable,
      );
      await tester.tap(find.text('Ferry'));
      await tester.pumpAndSettle();

      // Ferry computes range fare:
      // min: 120 + (12 - 4) * 8 = 184.00, max: 220 + (12 - 4) * 12 = 316.00
      await tester.scrollUntilVisible(
        find.textContaining('184.00'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('184.00'), findsOneWidget);
      expect(find.textContaining('316.00'), findsOneWidget);
      expect(find.text('Estimated'), findsWidgets);

      // Select Light Rail -> shows station-to-station rail fallback notice
      await tester.scrollUntilVisible(
        find.text('Mode of Transport'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find.text('Light Rail'),
        120,
        scrollable: find.byType(Scrollable).at(1),
      );
      await tester.tap(find.text('Light Rail'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Station-to-station fares apply when loaded'),
        findsOneWidget,
      );
    },
  );

  test('AssetRouteGeometryStore parses both flat and multi-segment GPX routes cleanly', () async {
    final fakeJson = jsonEncode({
      'single_route': [
        [13.90, 121.05],
        [13.91, 121.06],
      ],
      'split_route': [
        [
          [13.90, 121.05],
          [13.91, 121.06],
        ],
        [
          [13.95, 121.10],
          [13.96, 121.11],
        ],
      ],
    });
    final store = AssetRouteGeometryStore(loadString: (_) async => fakeJson);

    final singleSegs = await store.getRouteSegments('single_route');
    expect(singleSegs, hasLength(1));
    expect(singleSegs.first, hasLength(2));

    final splitSegs = await store.getRouteSegments('split_route');
    expect(splitSegs, hasLength(2));
    expect(splitSegs[0], hasLength(2));
    expect(splitSegs[1], hasLength(2));
  });

  testWidgets(
    'Settings Personal includes budget, preferred transport, money/speed slider, and primary Fare Estimator',
    (tester) async {
      final repo = _MultiModeFakeRepository(const []);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(home: Scaffold(body: SettingsScreen()));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Personal'));
      await tester.pumpAndSettle();

      expect(find.text('Max Trip Budget (PHP)'), findsOneWidget);
      expect(find.text('Preferred Transport'), findsOneWidget);
      expect(find.text('Money vs. Speed Priority'), findsOneWidget);
      await tester.tap(find.text('₱50'));
      await tester.pumpAndSettle();
      expect(container.read(commutePreferencesProvider).maxBudgetPhp, 50.0);

      await tester.scrollUntilVisible(
        find.text('Fare Estimator'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Fare Estimator'), findsOneWidget);
      final iconWidget = tester.widget<Icon>(
        find.byIcon(Icons.calculate_outlined),
      );
      expect(iconWidget.color, AppColors.primary);
    },
  );

  test(
    'AssistantToolbox planTrip respects Personal budget and preferred mode',
    () async {
      final busRoute = JeepneyRoute(
        id: 'r_bus_pref',
        code: 'BUS-1',
        name: 'Highway Bus',
        origin: 'Start',
        destination: 'End',
        notes: null,
        mode: TransportMode.bus,
        minLat: 13.93,
        maxLat: 13.97,
        minLng: 121.14,
        maxLng: 121.17,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final jeepRoute = JeepneyRoute(
        id: 'r_jeep_alt',
        code: 'PUJ-1',
        name: 'Local Jeep',
        origin: 'Start',
        destination: 'End',
        notes: null,
        mode: TransportMode.jeepney,
        minLat: 13.93,
        maxLat: 13.97,
        minLng: 121.14,
        maxLng: 121.17,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );

      final repo = _MultiModeFakeRepository(
        [jeepRoute, busRoute],
        stopsByRouteId: {
          'r_bus_pref': const [
            RouteStop(
              id: 's_bus_1',
              routeId: 'r_bus_pref',
              stopOrder: 1,
              stopName: 'Bus Start Terminal',
              latitude: 13.94,
              longitude: 121.15,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 's_bus_2',
              routeId: 'r_bus_pref',
              stopOrder: 2,
              stopName: 'Bus End Terminal',
              latitude: 13.96,
              longitude: 121.16,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
      );
      final geom = InMemoryRouteGeometryStore({
        'r_bus_pref': const [LatLng(13.94, 121.15), LatLng(13.96, 121.16)],
        'r_jeep_alt': const [LatLng(13.94, 121.15), LatLng(13.96, 121.16)],
      });
      final planner = DefaultTripPlannerService(
        repository: repo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: geom,
      );

      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: planner,
        readCommutePreferences: () => const CommutePreferences(
          maxBudgetPhp: 25.0,
          preferredModes: {TransportMode.bus},
          moneyVsSpeedRatio: 0.85,
        ),
      );

      final res = await toolbox.execute(
        const AssistantToolCall(
          name: 'plan_trip',
          arguments: {
            'origin_lat': 13.94,
            'origin_lng': 121.15,
            'destination_lat': 13.96,
            'destination_lng': 121.16,
          },
        ),
      );

      expect(res.success, isTrue);
      expect(res.data['applied_budget_php'], 25.0);
      expect(res.data['preferred_modes'], ['Bus']);
      final opts = res.data['options'] as List<dynamic>;
      final top = opts.first as Map<String, dynamic>;
      final legs = top['legs'] as List<dynamic>;
      final routeMap =
          (legs.first as Map<String, dynamic>)['jeepney_route']
              as Map<String, dynamic>;
      expect(routeMap['code'], 'BUS-1');

      // Too tight personal budget rejects 15-PHP transit options cleanly
      final tightToolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: planner,
        readCommutePreferences: () =>
            const CommutePreferences(maxBudgetPhp: 5.0),
      );
      final blocked = await tightToolbox.planTrip(
        origin: const LatLng(13.94, 121.15),
        destination: const LatLng(13.96, 121.16),
        maxWalkingKm: 0.5,
      );
      expect(blocked.success, isFalse);
      expect(blocked.errorMessage, contains('budget'));
    },
  );

  testWidgets(
    'DataStatusScreen shows app version, bounds, and vehicle breakdown, and Settings Help opens commuter guide',
    (tester) async {
      final repo = _MultiModeFakeRepository([
        _makeRoute(
          id: 'bus_1',
          mode: TransportMode.bus,
          lat: 13.94,
          lng: 121.16,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: DataStatusScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('App version'), findsOneWidget);
      expect(find.text('1.1.0+2'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Geographic bounds'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Geographic bounds'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Routes by Vehicle Type'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Routes by Vehicle Type'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Help'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Help'));
      await tester.pumpAndSettle();

      expect(find.text('Drop a Pin or Search Places'), findsOneWidget);
      expect(
        find.text('Stop-Based vs. Flexible Jeepney Boarding'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Personalize Budget, Modes & AI'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Personalize Budget, Modes & AI'), findsOneWidget);
    },
  );

  test('Stop-based non-jeepneys reject mid-polyline boarding while jeepneys allow corridor hailing', () async {
    final busRoute = JeepneyRoute(
      id: 'bus_corridor',
      code: 'BUS-SB',
      name: 'Stop-Based Highway Bus',
      origin: 'South Terminal',
      destination: 'North Terminal',
      notes: null,
      mode: TransportMode.bus,
      minLat: 13.93,
      maxLat: 13.99,
      minLng: 121.14,
      maxLng: 121.16,
      source: 'test',
      lastVerified: '2026-11-25',
      isSample: false,
    );
    final jeepRoute = JeepneyRoute(
      id: 'jeep_corridor',
      code: 'PUJ-FLX',
      name: 'Flexible Highway Jeep',
      origin: 'South Terminal',
      destination: 'North Terminal',
      notes: null,
      mode: TransportMode.jeepney,
      minLat: 13.93,
      maxLat: 13.99,
      minLng: 121.14,
      maxLng: 121.16,
      source: 'test',
      lastVerified: '2026-11-25',
      isSample: false,
    );
    final stopsMap = <String, List<RouteStop>>{
      'bus_corridor': const [
        RouteStop(
          id: 'sb_1',
          routeId: 'bus_corridor',
          stopOrder: 1,
          stopName: 'South Bus Terminal',
          latitude: 13.940,
          longitude: 121.150,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
        RouteStop(
          id: 'sb_2',
          routeId: 'bus_corridor',
          stopOrder: 2,
          stopName: 'North Bus Terminal',
          latitude: 13.980,
          longitude: 121.150,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
      ],
      'jeep_corridor': const [
        RouteStop(
          id: 'jf_1',
          routeId: 'jeep_corridor',
          stopOrder: 1,
          stopName: 'South Jeep Terminal',
          latitude: 13.940,
          longitude: 121.150,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
        RouteStop(
          id: 'jf_2',
          routeId: 'jeep_corridor',
          stopOrder: 2,
          stopName: 'North Jeep Terminal',
          latitude: 13.980,
          longitude: 121.150,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
      ],
    };

    final trackPoints = const [
      LatLng(13.940, 121.150),
      LatLng(13.960, 121.150),
      LatLng(13.980, 121.150),
    ];
    final geom = InMemoryRouteGeometryStore({
      'bus_corridor': trackPoints,
      'jeep_corridor': trackPoints,
    });

    // 1) Mid-corridor origin/destination (~2.2 km from either terminal):
    // Bus MUST NOT allow boarding mid-polyline; only Jeepney succeeds.
    final busOnlyPlanner = DefaultTripPlannerService(
      repository: _MultiModeFakeRepository([
        busRoute,
      ], stopsByRouteId: stopsMap),
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
      routeGeometryStore: geom,
    );
    final midBusResult = await busOnlyPlanner.planTrip(
      const TripPlanRequest(
        origin: LatLng(13.956, 121.150),
        destination: LatLng(13.964, 121.150),
        maxWalkingKm: 0.6,
      ),
    );
    expect(midBusResult.hasOptions, isFalse);

    final combinedPlanner = DefaultTripPlannerService(
      repository: _MultiModeFakeRepository([
        busRoute,
        jeepRoute,
      ], stopsByRouteId: stopsMap),
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
      routeGeometryStore: geom,
    );
    final midCombined = await combinedPlanner.planTrip(
      const TripPlanRequest(
        origin: LatLng(13.956, 121.150),
        destination: LatLng(13.964, 121.150),
        maxWalkingKm: 0.6,
      ),
    );
    expect(midCombined.hasOptions, isTrue);
    expect(midCombined.options.length, 1);
    final rideLeg = midCombined.options.first.legs.singleWhere(
      (l) => l.mode == PlannedLegMode.jeepney,
    );
    expect(rideLeg.jeepneyRoute?.code, 'PUJ-FLX');

    // 2) Origin/destination near defined terminals: Bus boards strictly at exact stop names/coords.
    final terminalBus = await busOnlyPlanner.planTrip(
      const TripPlanRequest(
        origin: LatLng(13.9405, 121.1502),
        destination: LatLng(13.9795, 121.1502),
        maxWalkingKm: 0.6,
      ),
    );
    expect(terminalBus.hasOptions, isTrue);
    final busLeg = terminalBus.options.first.legs.singleWhere(
      (l) => l.mode == PlannedLegMode.jeepney,
    );
    expect(busLeg.fromName, 'South Bus Terminal');
    expect(busLeg.toName, 'North Bus Terminal');
    expect(busLeg.from, const LatLng(13.940, 121.150));
    expect(busLeg.to, const LatLng(13.980, 121.150));
  });

  test('Trip planner & AI toolbox cap results at 5 with preferred modes first and updated prompts', () async {
    // Origin (13.940, 121.150) -> Dest (13.980, 121.150) (~4.44 km).
    // Shifting endpoints inward by delta shrinks ride length & fare while
    // increasing walking distance, making every route Pareto non-dominated.
    final specs =
        <({String id, String code, TransportMode mode, double delta})>[
          for (var i = 0; i < 5; i++)
            (
              id: 'j_${i + 1}',
              code: 'J-${i + 1}',
              mode: TransportMode.jeepney,
              delta: i * 0.0005,
            ),
          for (var i = 0; i < 3; i++)
            (
              id: 'b_${i + 1}',
              code: 'B-${i + 1}',
              mode: TransportMode.bus,
              delta: i * 0.0006,
            ),
        ];
    final routes = <JeepneyRoute>[
      for (final s in specs)
        JeepneyRoute(
          id: s.id,
          code: s.code,
          name: '${s.mode.label} Line ${s.code}',
          origin: 'Start',
          destination: 'End',
          notes: null,
          mode: s.mode,
          minLat: 13.93,
          maxLat: 13.99,
          minLng: 121.14,
          maxLng: 121.16,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
    ];
    final stopsMap = <String, List<RouteStop>>{
      for (final s in specs)
        s.id: [
          RouteStop(
            id: '${s.id}_s1',
            routeId: s.id,
            stopOrder: 1,
            stopName: '${s.code} Start',
            latitude: 13.940 + s.delta,
            longitude: 121.150,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
          RouteStop(
            id: '${s.id}_s2',
            routeId: s.id,
            stopOrder: 2,
            stopName: '${s.code} End',
            latitude: 13.980 - s.delta,
            longitude: 121.150,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
        ],
    };
    final geom = InMemoryRouteGeometryStore({
      for (final s in specs)
        s.id: [
          LatLng(13.940 + s.delta, 121.150),
          LatLng(13.980 - s.delta, 121.150),
        ],
    });

    final repo = _MultiModeFakeRepository(routes, stopsByRouteId: stopsMap);
    final planner = DefaultTripPlannerService(
      repository: repo,
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
      routeGeometryStore: geom,
    );
    final toolbox = AssistantToolbox(
      repository: repo,
      geocodingService: const NoOpGeocodingService(),
      tripPlannerService: planner,
      readCommutePreferences: () =>
          const CommutePreferences(preferredModes: {TransportMode.bus}),
    );

    final res = await toolbox.planTrip(
      origin: const LatLng(13.940, 121.150),
      destination: const LatLng(13.980, 121.150),
      maxWalkingKm: 1.0,
    );
    expect(res.success, isTrue);
    final opts = res.data['options'] as List<dynamic>;
    expect(opts.length, 5);
    // All 3 Bus routes must come first ahead of Jeepneys.
    for (var i = 0; i < 3; i++) {
      final legs = (opts[i] as Map<String, dynamic>)['legs'] as List<dynamic>;
      final leg = legs.firstWhere(
        (l) => (l as Map<String, dynamic>)['jeepney_route'] != null,
      ) as Map<String, dynamic>;
      final routeMap = leg['jeepney_route'] as Map<String, dynamic>;
      expect(routeMap['mode'], 'bus');
    }

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final welcome = container.read(assistantChatProvider).messages.first.text;
    expect(welcome, isNot(contains('Lipa City jeepney routes')));
    expect(welcome.toLowerCase(), contains('bus'));
    expect(welcome.toLowerCase(), contains('ferries'));

    expect(
      GeminiAssistantService.systemInstruction.toLowerCase(),
      contains('stop-based'),
    );
    expect(
      GeminiAssistantService.systemInstruction.toLowerCase(),
      contains('at most 5'),
    );
  });

  test(
    'Multi-route stitching connects non-overlapping feeder + main routes and tricolor egress avoids marathon walks',
    () async {
      // Scenario A: Origin (13.940, 121.150) -> Dest (13.990, 121.180) (~6.4 km, >1 hr walk)
      // Route A (Jeepney J-FEED): (13.940, 121.150) -> (13.940, 121.180)
      // Route B (Stop-based Bus BUS-MAIN): Hub Terminal (13.9405, 121.180) -> North Mall (13.990, 121.180)
      final feedJeep = JeepneyRoute(
        id: 'r_feed',
        code: 'J-FEED',
        name: 'East Feeder Jeep',
        origin: 'West Point',
        destination: 'Hub',
        notes: null,
        mode: TransportMode.jeepney,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.145,
        maxLng: 121.185,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final mainBus = JeepneyRoute(
        id: 'r_main_bus',
        code: 'BUS-MAIN',
        name: 'North Trunk Bus',
        origin: 'Hub Terminal',
        destination: 'North Mall',
        notes: null,
        mode: TransportMode.bus,
        minLat: 13.938,
        maxLat: 13.995,
        minLng: 121.175,
        maxLng: 121.185,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );

      final stitchedRepo = _MultiModeFakeRepository(
        [feedJeep, mainBus],
        stopsByRouteId: {
          'r_feed': const [
            RouteStop(
              id: 'jf_s1',
              routeId: 'r_feed',
              stopOrder: 1,
              stopName: 'West Point',
              latitude: 13.940,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'jf_s2',
              routeId: 'r_feed',
              stopOrder: 2,
              stopName: 'Hub Crossing',
              latitude: 13.940,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
          'r_main_bus': const [
            RouteStop(
              id: 'bm_s1',
              routeId: 'r_main_bus',
              stopOrder: 1,
              stopName: 'Hub Terminal',
              latitude: 13.9405,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'bm_s2',
              routeId: 'r_main_bus',
              stopOrder: 2,
              stopName: 'North Mall Terminal',
              latitude: 13.990,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
      );
      final stitchedGeom = InMemoryRouteGeometryStore({
        'r_feed': const [LatLng(13.940, 121.150), LatLng(13.940, 121.180)],
        'r_main_bus': const [LatLng(13.9405, 121.180), LatLng(13.990, 121.180)],
      });
      final planner = DefaultTripPlannerService(
        repository: stitchedRepo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: stitchedGeom,
      );

      final stitched = await planner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.940, 121.150),
          destination: LatLng(13.990, 121.180),
          maxWalkingKm: 1.0,
          maxTransfers: 1,
        ),
      );
      expect(stitched.hasOptions, isTrue);
      final opt = stitched.options.first;
      expect(opt.transfers, 1);
      expect(opt.walkingDistanceKm, lessThan(0.2));
      final rideLegs = opt.legs
          .where((l) => l.jeepneyRoute != null)
          .toList(growable: false);
      expect(rideLegs.length, 2);
      expect(rideLegs[0].jeepneyRoute?.code, 'J-FEED');
      expect(rideLegs[1].jeepneyRoute?.code, 'BUS-MAIN');
      expect(rideLegs[1].fromName, 'Hub Terminal');
      expect(rideLegs[1].toName, 'North Mall Terminal');

      // Scenario B: Route ends ~2.0 km (~24 min walk) short of destination inside a Tricycle zone;
      // tricycle egress stitches onto the end so walking stays ~0 km.
      const egressZone = TricycleZone(
        id: 'tz_north',
        name: 'North Poblacion TODA',
        description: 'North Poblacion service area',
        boundaryNotes: 'Subdivision gates along North Ave',
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final egressPlace = const Place(
        id: 'p_north',
        name: 'North Subdiv Gate',
        category: 'subdivision',
        latitude: 14.008,
        longitude: 121.180,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final egressRepo = _MultiModeFakeRepository(
        [mainBus],
        stopsByRouteId: {
          'r_main_bus': const [
            RouteStop(
              id: 'bm_s1',
              routeId: 'r_main_bus',
              stopOrder: 1,
              stopName: 'Hub Terminal',
              latitude: 13.9405,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'bm_s2',
              routeId: 'r_main_bus',
              stopOrder: 2,
              stopName: 'North Mall Terminal',
              latitude: 13.990,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
        zones: [egressZone],
        zonePlaces: {'tz_north': [egressPlace]},
      );
      final egressPlanner = DefaultTripPlannerService(
        repository: egressRepo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: stitchedGeom,
      );

      final egressPlan = await egressPlanner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.9405, 121.180),
          destination: LatLng(14.008, 121.180),
          maxWalkingKm: 1.0,
          maxTransfers: 1,
        ),
      );
      expect(egressPlan.hasOptions, isTrue);
      final egressOpt = egressPlan.options.first;
      expect(egressOpt.legs.any((l) => l.mode == PlannedLegMode.tricycle), isTrue);
      expect(egressOpt.walkingDistanceKm, lessThan(0.1));

      // Scenario C: No tricycle zone exists, and BUS-A -> RAIL-B stops are ~1.8 km apart
      // (~22 min walk); an available UV Express/Van bridge route stitches them together.
      final legARoute = JeepneyRoute(
        id: 'r_bus_west',
        code: 'BUS-A',
        name: 'West Bus',
        origin: 'West Origin',
        destination: 'Transfer West',
        notes: null,
        mode: TransportMode.bus,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.145,
        maxLng: 121.165,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final bridgeVan = JeepneyRoute(
        id: 'r_van_bridge',
        code: 'VAN-BR',
        name: 'Connector Van',
        origin: 'Transfer West',
        destination: 'Transfer East',
        notes: null,
        mode: TransportMode.van,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.158,
        maxLng: 121.185,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final legBRoute = JeepneyRoute(
        id: 'r_rail_east',
        code: 'RAIL-B',
        name: 'East Rail',
        origin: 'Transfer East',
        destination: 'East Dest',
        notes: null,
        mode: TransportMode.lightRail,
        minLat: 13.938,
        maxLat: 13.995,
        minLng: 121.175,
        maxLng: 121.185,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final bridgeRepo = _MultiModeFakeRepository(
        [legARoute, bridgeVan, legBRoute],
        stopsByRouteId: {
          'r_bus_west': const [
            RouteStop(
              id: 'bw_1',
              routeId: 'r_bus_west',
              stopOrder: 1,
              stopName: 'West Origin',
              latitude: 13.940,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'bw_2',
              routeId: 'r_bus_west',
              stopOrder: 2,
              stopName: 'Transfer West Stop',
              latitude: 13.940,
              longitude: 121.160,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
          'r_van_bridge': const [
            RouteStop(
              id: 'vb_1',
              routeId: 'r_van_bridge',
              stopOrder: 1,
              stopName: 'Transfer West Van Bay',
              latitude: 13.940,
              longitude: 121.1602,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'vb_2',
              routeId: 'r_van_bridge',
              stopOrder: 2,
              stopName: 'Transfer East Van Bay',
              latitude: 13.940,
              longitude: 121.1798,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
          'r_rail_east': const [
            RouteStop(
              id: 're_1',
              routeId: 'r_rail_east',
              stopOrder: 1,
              stopName: 'Transfer East Station',
              latitude: 13.940,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 're_2',
              routeId: 'r_rail_east',
              stopOrder: 2,
              stopName: 'East Terminal',
              latitude: 13.990,
              longitude: 121.180,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
      );
      final bridgePlanner = DefaultTripPlannerService(
        repository: bridgeRepo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: InMemoryRouteGeometryStore({
          'r_bus_west': const [LatLng(13.940, 121.150), LatLng(13.940, 121.160)],
          'r_van_bridge': const [LatLng(13.940, 121.1602), LatLng(13.940, 121.1798)],
          'r_rail_east': const [LatLng(13.940, 121.180), LatLng(13.990, 121.180)],
        }),
      );

      final bridgePlan = await bridgePlanner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.940, 121.150),
          destination: LatLng(13.990, 121.180),
          maxWalkingKm: 1.0,
          maxTransfers: 2,
        ),
      );
      expect(bridgePlan.hasOptions, isTrue);
      final bridgeOpt = bridgePlan.options.first;
      final codes = bridgeOpt.legs
          .where((l) => l.jeepneyRoute != null)
          .map((l) => l.jeepneyRoute!.code)
          .toList();
      expect(codes, ['BUS-A', 'VAN-BR', 'RAIL-B']);
      expect(bridgeOpt.walkingDistanceKm, lessThan(0.2));

      // Scenario D: Exact user example: Origin -> [~25-30 min walk] -> Bus Stop A -> Bus -> Dest.
      // Bus Stop A (121.174) sits mid-way along a 2-vertex Jeepney corridor (121.150 -> 121.190),
      // so exact corridor projection drops the commuter right at Bus Stop A instead of discarding Bus.
      final passByJeep = JeepneyRoute(
        id: 'r_pass_jeep',
        code: 'PUJ-EW',
        name: 'East-West Highway Jeep',
        origin: 'West Point',
        destination: 'Far East',
        notes: null,
        mode: TransportMode.jeepney,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.145,
        maxLng: 121.195,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final midStopBus = JeepneyRoute(
        id: 'r_mid_bus',
        code: 'BUS-N',
        name: 'North Express Bus',
        origin: 'Bus Stop A',
        destination: 'North Terminal',
        notes: null,
        mode: TransportMode.bus,
        minLat: 13.938,
        maxLat: 13.995,
        minLng: 121.170,
        maxLng: 121.178,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final exactRepo = _MultiModeFakeRepository(
        [passByJeep, midStopBus],
        stopsByRouteId: {
          'r_pass_jeep': const [
            RouteStop(
              id: 'pj_1',
              routeId: 'r_pass_jeep',
              stopOrder: 1,
              stopName: 'West Point',
              latitude: 13.940,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'pj_2',
              routeId: 'r_pass_jeep',
              stopOrder: 2,
              stopName: 'Far East',
              latitude: 13.940,
              longitude: 121.190,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
          'r_mid_bus': const [
            RouteStop(
              id: 'mb_1',
              routeId: 'r_mid_bus',
              stopOrder: 1,
              stopName: 'Bus Stop A',
              latitude: 13.940,
              longitude: 121.174,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'mb_2',
              routeId: 'r_mid_bus',
              stopOrder: 2,
              stopName: 'North Terminal',
              latitude: 13.990,
              longitude: 121.174,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
      );
      final exactPlanner = DefaultTripPlannerService(
        repository: exactRepo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: InMemoryRouteGeometryStore({
          'r_pass_jeep': const [
            LatLng(13.940, 121.150),
            LatLng(13.940, 121.190),
          ],
          'r_mid_bus': const [
            LatLng(13.940, 121.174),
            LatLng(13.990, 121.174),
          ],
        }),
      );
      final exactResult = await exactPlanner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.940, 121.150),
          destination: LatLng(13.990, 121.174),
          maxWalkingKm: 0.8,
          maxTransfers: 1,
        ),
      );
      expect(exactResult.hasOptions, isTrue);
      final exactOpt = exactResult.options.first;
      expect(exactOpt.walkingDistanceKm, lessThan(0.05));
      final exactRideLegs = exactOpt.legs
          .where((l) => l.jeepneyRoute != null)
          .toList(growable: false);
      expect(exactRideLegs.map((l) => l.jeepneyRoute!.code).toList(), [
        'PUJ-EW',
        'BUS-N',
      ]);
      expect(exactRideLegs[1].fromName, 'Bus Stop A');

      // Scenario E: >4 km intermediate Jeepney bridge between Bus -> Rail (~7 km gap)
      final westBus7 = JeepneyRoute(
        id: 'r_b7',
        code: 'BUS-W7',
        name: 'West Bus',
        origin: 'Origin',
        destination: 'West Hub',
        notes: null,
        mode: TransportMode.bus,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.145,
        maxLng: 121.166,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final midJeep7 = JeepneyRoute(
        id: 'r_j7',
        code: 'PUJ-7KM',
        name: 'Cross-Town Jeep',
        origin: 'West Hub',
        destination: 'East Rail Terminal',
        notes: null,
        mode: TransportMode.jeepney,
        minLat: 13.935,
        maxLat: 13.945,
        minLng: 121.160,
        maxLng: 121.225,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final eastRail7 = JeepneyRoute(
        id: 'r_r7',
        code: 'RAIL-E7',
        name: 'East Rail',
        origin: 'East Rail Terminal',
        destination: 'Far North',
        notes: null,
        mode: TransportMode.lightRail,
        minLat: 13.938,
        maxLat: 13.995,
        minLng: 121.215,
        maxLng: 121.225,
        source: 'test',
        lastVerified: '2026-11-25',
        isSample: false,
      );
      final longBridgeRepo = _MultiModeFakeRepository(
        [westBus7, midJeep7, eastRail7],
        stopsByRouteId: {
          'r_b7': const [
            RouteStop(
              id: 'b7_1',
              routeId: 'r_b7',
              stopOrder: 1,
              stopName: 'West Start',
              latitude: 13.940,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'b7_2',
              routeId: 'r_b7',
              stopOrder: 2,
              stopName: 'West Hub',
              latitude: 13.940,
              longitude: 121.162,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
          'r_r7': const [
            RouteStop(
              id: 'r7_1',
              routeId: 'r_r7',
              stopOrder: 1,
              stopName: 'East Rail Terminal',
              latitude: 13.940,
              longitude: 121.220,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'r7_2',
              routeId: 'r_r7',
              stopOrder: 2,
              stopName: 'Far North',
              latitude: 13.990,
              longitude: 121.220,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        },
      );
      final longBridgePlanner = DefaultTripPlannerService(
        repository: longBridgeRepo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: InMemoryRouteGeometryStore({
          'r_b7': const [LatLng(13.940, 121.150), LatLng(13.940, 121.162)],
          'r_j7': const [LatLng(13.940, 121.162), LatLng(13.940, 121.222)],
          'r_r7': const [LatLng(13.940, 121.220), LatLng(13.990, 121.220)],
        }),
      );
      final longBridgeResult = await longBridgePlanner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.940, 121.150),
          destination: LatLng(13.990, 121.220),
          maxWalkingKm: 0.8,
          maxTransfers: 2,
        ),
      );
      expect(longBridgeResult.hasOptions, isTrue);
      final longCodes = longBridgeResult.options.first.legs
          .where((l) => l.jeepneyRoute != null)
          .map((l) => l.jeepneyRoute!.code)
          .toList();
      expect(longCodes, ['BUS-W7', 'PUJ-7KM', 'RAIL-E7']);
      expect(longBridgeResult.options.first.walkingDistanceKm, lessThan(0.1));
    },
  );

  testWidgets('FormattedChatText renders **bold** Markdown spans in AI chat', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FormattedChatText(
            'Take **BUS-01** from **Hub Terminal** for **PHP 15.00**.',
          ),
        ),
      ),
    );

    expect(
      find.text('Take BUS-01 from Hub Terminal for PHP 15.00.'),
      findsOneWidget,
    );
    final richText = tester.widget<RichText>(find.byType(RichText));
    final boldTexts = <String>[];
    richText.text.visitChildren((span) {
      if (span is TextSpan &&
          span.text != null &&
          span.style?.fontWeight == FontWeight.w700) {
        boldTexts.add(span.text!);
      }
      return true;
    });
    expect(boldTexts, ['BUS-01', 'Hub Terminal', 'PHP 15.00']);
  });

  testWidgets('Personal Walking Threshold setting updates provider and constrains AI trip planning', (
    tester,
  ) async {
    final bus = _makeRoute(
      id: 'bus_walk_t',
      mode: TransportMode.bus,
      lat: 13.940,
      lng: 121.150,
    );
    final repo = _MultiModeFakeRepository(
      [bus],
      stopsByRouteId: {
        'bus_walk_t': const [
          RouteStop(
            id: 'wt_1',
            routeId: 'bus_walk_t',
            stopOrder: 1,
            stopName: 'Bus Start',
            latitude: 13.940,
            longitude: 121.150,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
          RouteStop(
            id: 'wt_2',
            routeId: 'bus_walk_t',
            stopOrder: 2,
            stopName: 'Bus End',
            latitude: 13.980,
            longitude: 121.150,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
        ],
      },
    );
    final container = ProviderContainer(
      overrides: [transitRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Personal'));
    await tester.pumpAndSettle();

    final listScrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Walking Threshold'),
      150,
      scrollable: listScrollable,
    );
    expect(find.text('Walking Threshold'), findsOneWidget);
    expect(find.text('Up to 1.2 km (~14 min walk)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('0.4 km'),
      150,
      scrollable: listScrollable,
    );
    await tester.tap(find.text('0.4 km'));
    await tester.pumpAndSettle();
    expect(container.read(commutePreferencesProvider).maxWalkingKm, 0.4);
    expect(find.text('Up to 0.4 km (~5 min walk)'), findsOneWidget);

    final planner = DefaultTripPlannerService(
      repository: repo,
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
      routeGeometryStore: InMemoryRouteGeometryStore({
        'bus_walk_t': const [LatLng(13.940, 121.150), LatLng(13.980, 121.150)],
      }),
    );
    final toolbox = AssistantToolbox(
      repository: repo,
      geocodingService: const NoOpGeocodingService(),
      tripPlannerService: planner,
      readCommutePreferences: () => container.read(commutePreferencesProvider),
    );

    // 0.66 km walk to Bus Start exceeds user's 0.4 km walking threshold.
    final blocked = await toolbox.execute(
      const AssistantToolCall(
        name: 'plan_trip',
        arguments: {
          'origin_lat': 13.934,
          'origin_lng': 121.150,
          'destination_lat': 13.980,
          'destination_lng': 121.150,
        },
      ),
    );
    expect(blocked.success, isFalse);
    expect(blocked.data['applied_max_walking_km'], 0.4);
    expect(blocked.errorMessage, contains('0.40 km'));

    // Resetting to 1.2 km allows the same trip cleanly.
    container.read(commutePreferencesProvider.notifier).setMaxWalkingKm(1.2);
    final allowed = await toolbox.execute(
      const AssistantToolCall(
        name: 'plan_trip',
        arguments: {
          'origin_lat': 13.934,
          'origin_lng': 121.150,
          'destination_lat': 13.980,
          'destination_lng': 121.150,
        },
      ),
    );
    expect(allowed.success, isTrue);
    expect(allowed.data['applied_max_walking_km'], 1.2);
  });

  test(
    'Trip planner defers roadRouteService lookups until after top-5 pruning',
    () async {
      final countingService = _CountingRoadRouteService();
      final routes = <JeepneyRoute>[
        for (var i = 0; i < 12; i++)
          JeepneyRoute(
            id: 'fast_r_$i',
            code: 'BUS-$i',
            name: 'Corridor Bus $i',
            origin: 'Start',
            destination: 'End',
            notes: null,
            mode: TransportMode.bus,
            minLat: 13.93,
            maxLat: 13.99,
            minLng: 121.14,
            maxLng: 121.17,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
      ];
      final stopsMap = <String, List<RouteStop>>{
        for (var i = 0; i < 12; i++)
          'fast_r_$i': [
            RouteStop(
              id: 'fs1_$i',
              routeId: 'fast_r_$i',
              stopOrder: 1,
              stopName: 'Start $i',
              latitude: 13.940 + i * 0.0002,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'fs2_$i',
              routeId: 'fast_r_$i',
              stopOrder: 2,
              stopName: 'End $i',
              latitude: 13.980 - i * 0.0002,
              longitude: 121.150,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
      };
      final geom = InMemoryRouteGeometryStore({
        for (var i = 0; i < 12; i++)
          'fast_r_$i': [
            LatLng(13.940 + i * 0.0002, 121.150),
            LatLng(13.980 - i * 0.0002, 121.150),
          ],
      });
      final planner = DefaultTripPlannerService(
        repository: _MultiModeFakeRepository(routes, stopsByRouteId: stopsMap),
        roadRouteService: countingService,
        fareCalculator: const FareCalculator(),
        routeGeometryStore: geom,
      );

      final result = await planner.planTrip(
        const TripPlanRequest(
          origin: LatLng(13.940, 121.150),
          destination: LatLng(13.980, 121.150),
          maxWalkingKm: 1.2,
          maxTransfers: 2,
        ),
      );
      expect(result.hasOptions, isTrue);
      // With 12 candidate routes (+ stitched pairs), deferred hydration keeps
      // getRoadRoute calls strictly bounded to the unique legs of the top <= 5 options.
      expect(countingService.calls, lessThanOrEqualTo(15));
    },
  );

  test(
    'Manual pinpointing exposes all 11 transit modes plus Walk with unique branding',
    () {
      expect(ExploreOptionMode.values.length, 12);
      expect(
        ExploreOptionMode.values.map((m) => m.label),
        containsAll([
          'Jeepney',
          'Tricycle',
          'Walk',
          'Bus',
          'UV Express',
          'Van',
          'Light Rail',
          'Subway',
          'Railway',
          'Train',
          'Ferry',
          'Motorboat',
        ]),
      );
      expect(ExploreOptionMode.fromValue('bus'), ExploreOptionMode.bus);
      expect(
        ExploreOptionMode.fromValue('share_taxi'),
        ExploreOptionMode.shareTaxi,
      );
      expect(
        ExploreOptionMode.fromValue('light_rail'),
        ExploreOptionMode.lightRail,
      );
      expect(ExploreOptionMode.fromValue('ferry'), ExploreOptionMode.ferry);
      expect(ExploreOptionMode.bus.supportsRouteSelection, isTrue);
      expect(ExploreOptionMode.walk.supportsRouteSelection, isFalse);
      expect(walkBrandColor, isNot(styleForTransportMode(TransportMode.jeepney).color));
    },
  );

  test(
    'Stitched routing filters to anchored routes before capping so unanchored passing routes cannot crowd out valid transfers',
    () async {
      // 25 passing bus routes whose bounding boxes cover both origin and dest
      // and sort alphabetically BEFORE the real connecting routes ("Z-*"),
      // yet have zero stops near origin/destination (mirrors SM Lipa -> BGC).
      final routes = <JeepneyRoute>[
        for (var i = 0; i < 25; i++)
          JeepneyRoute(
            id: 'passing_$i',
            code: '00-PASS-${i.toString().padLeft(2, '0')}',
            name: 'Passing Provincial Bus $i',
            origin: 'Far South',
            destination: 'Far North',
            mode: TransportMode.bus,
            notes: null,
            minLat: 13.80,
            maxLat: 14.70,
            minLng: 120.90,
            maxLng: 121.30,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
        const JeepneyRoute(
          id: 'leg_a_jeep',
          code: 'Z-LIPA-CALAMBA',
          name: 'Lipa City - Calamba City',
          origin: 'SM City Lipa',
          destination: 'Calamba Crossing',
          mode: TransportMode.jeepney,
          notes: null,
          minLat: 13.94,
          maxLat: 14.22,
          minLng: 121.14,
          maxLng: 121.17,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
        const JeepneyRoute(
          id: 'leg_b_bus',
          code: 'Z-CALAMBA-BGC',
          name: 'Calamba - BGC P2P Bus',
          origin: 'SM City Calamba',
          destination: 'BGC Market! Market!',
          mode: TransportMode.bus,
          notes: null,
          minLat: 14.20,
          maxLat: 14.56,
          minLng: 121.05,
          maxLng: 121.17,
          source: 'test',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
      ];

      final stopsMap = <String, List<RouteStop>>{
        for (var i = 0; i < 25; i++)
          'passing_$i': [
            RouteStop(
              id: 'p_${i}_1',
              routeId: 'passing_$i',
              stopOrder: 1,
              stopName: 'Far South Terminal',
              latitude: 13.82,
              longitude: 121.16,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
            RouteStop(
              id: 'p_${i}_2',
              routeId: 'passing_$i',
              stopOrder: 2,
              stopName: 'Far North Terminal',
              latitude: 14.68,
              longitude: 121.05,
              source: 'test',
              lastVerified: '2026-11-25',
              isSample: false,
            ),
          ],
        'leg_a_jeep': const [
          RouteStop(
            id: 'a_1',
            routeId: 'leg_a_jeep',
            stopOrder: 1,
            stopName: 'SM City Lipa',
            latitude: 13.9541,
            longitude: 121.1620,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
          RouteStop(
            id: 'a_2',
            routeId: 'leg_a_jeep',
            stopOrder: 2,
            stopName: 'Calamba Crossing',
            latitude: 14.2060,
            longitude: 121.1560,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
        ],
        'leg_b_bus': const [
          RouteStop(
            id: 'b_1',
            routeId: 'leg_b_bus',
            stopOrder: 1,
            stopName: 'SM City Calamba',
            latitude: 14.2055,
            longitude: 121.1558,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
          RouteStop(
            id: 'b_2',
            routeId: 'leg_b_bus',
            stopOrder: 2,
            stopName: 'BGC Market! Market!',
            latitude: 14.5487,
            longitude: 121.0565,
            source: 'test',
            lastVerified: '2026-11-25',
            isSample: false,
          ),
        ],
      };

      final planner = DefaultTripPlannerService(
        repository: _MultiModeFakeRepository(routes, stopsByRouteId: stopsMap),
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      );

      final result = await planner.planTrip(
        const TripPlanRequest(
          originName: 'SM City Lipa Grand Terminal',
          origin: LatLng(13.954163, 121.162019),
          destinationName: 'BGC/Market Market',
          destination: LatLng(14.548678, 121.056457),
          maxWalkingKm: 1.2,
          maxTransfers: 2,
        ),
      );

      expect(result.hasOptions, isTrue);
      final routeCodes = result.options.first.legs
          .where((l) => l.jeepneyRoute != null)
          .map((l) => l.jeepneyRoute!.code)
          .toList();
      expect(routeCodes, equals(['Z-LIPA-CALAMBA', 'Z-CALAMBA-BGC']));
    },
  );

  test(
    'Real assets: SM City Lipa Grand Terminal to BGC Market! Market! finds grounded multi-leg routes',
    () async {
      final rawRoutes =
          jsonDecode(File('assets/data/jeepney_routes.json').readAsStringSync())
              as List<dynamic>;
      final rawStops =
          jsonDecode(File('assets/data/route_stops.json').readAsStringSync())
              as List<dynamic>;

      final routes = <JeepneyRoute>[
        for (final item in rawRoutes)
          JeepneyRoute(
            id: (item as Map<String, dynamic>)['id'] as String,
            code: item['code'] as String,
            name: item['name'] as String,
            origin: item['origin'] as String,
            destination: item['destination'] as String,
            mode:
                TransportMode.tryParse(item['mode'] as String?) ??
                TransportMode.jeepney,
            notes: item['notes'] as String?,
            minLat: (item['min_lat'] as num?)?.toDouble(),
            maxLat: (item['max_lat'] as num?)?.toDouble(),
            minLng: (item['min_lng'] as num?)?.toDouble(),
            maxLng: (item['max_lng'] as num?)?.toDouble(),
            source: (item['source'] as String?) ?? 'asset',
            lastVerified: (item['last_verified'] as String?) ?? '2026-11-25',
            isSample: item['is_sample'] == true,
          ),
      ];
      final stopsByRouteId = <String, List<RouteStop>>{};
      for (final item in rawStops) {
        final m = item as Map<String, dynamic>;
        final stop = RouteStop(
          id: m['id'] as String,
          routeId: m['route_id'] as String,
          stopOrder: (m['stop_order'] as num).toInt(),
          stopName: m['stop_name'] as String,
          latitude: (m['latitude'] as num?)?.toDouble(),
          longitude: (m['longitude'] as num?)?.toDouble(),
          source: m['source'] as String?,
          lastVerified: m['last_verified'] as String?,
          isSample: m['is_sample'] == true,
        );
        (stopsByRouteId[stop.routeId] ??= <RouteStop>[]).add(stop);
      }
      for (final list in stopsByRouteId.values) {
        list.sort((a, b) => a.stopOrder.compareTo(b.stopOrder));
      }

      // Guard against regressions back to 2-endpoint OSM routes:
      // LRT Line 1 and EDSA Carousel must keep their OSM intermediate stops.
      final lrt1Stops = stopsByRouteId['route_light_rail_159'] ?? const [];
      final edsaStops = stopsByRouteId['route_bus_363'] ?? const [];
      expect(lrt1Stops.length, greaterThan(10));
      expect(edsaStops.length, greaterThan(10));
      expect(
        lrt1Stops.any((s) => s.stopName.trim() == '/'),
        isFalse,
      );

      final geomStore = AssetRouteGeometryStore(
        loadString: (path) => File(path).readAsString(),
      );
      final planner = DefaultTripPlannerService(
        repository: _MultiModeFakeRepository(
          routes,
          stopsByRouteId: stopsByRouteId,
        ),
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
        routeGeometryStore: geomStore,
      );

      final origins = <(String, LatLng)>[
        ('SM City Lipa Grand Terminal', const LatLng(13.954163, 121.162019)),
        ('Robinsons Place Lipa', const LatLng(13.9412, 121.1508)),
        ('De La Salle Lipa', const LatLng(13.9412, 121.1474)),
        ('Batangas City Grand Terminal', const LatLng(13.7900, 121.0622)),
      ];

      for (final (originName, originCoord) in origins) {
        final result = await planner.planTrip(
          TripPlanRequest(
            originName: originName,
            origin: originCoord,
            destinationName: 'BGC/Market Market',
            destination: const LatLng(14.548678, 121.056457),
            maxWalkingKm: 1.2,
            maxTransfers: 2,
          ),
        );

        expect(
          result.hasOptions,
          isTrue,
          reason: '$originName -> BGC failed: ${result.failureReason}',
        );
        expect(result.options.length, lessThanOrEqualTo(5));
        for (final opt in result.options) {
          expect(opt.walkingDistanceKm, lessThanOrEqualTo(1.2));
          expect(opt.transfers, lessThanOrEqualTo(2));
          expect(opt.legs.where((l) => l.jeepneyRoute != null), isNotEmpty);
        }
      }
    },
  );

  test(
    'Long-distance trip with no transit routes does not blame maxWalkingKm from rejected walk-only fallback',
    () async {
      final planner = DefaultTripPlannerService(
        repository: _MultiModeFakeRepository(const []),
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      );

      final result = await planner.planTrip(
        const TripPlanRequest(
          originName: 'Lipa',
          origin: LatLng(13.954163, 121.162019),
          destinationName: 'BGC/Market Market',
          destination: LatLng(14.548678, 121.056457),
          maxWalkingKm: 1.2,
          maxTransfers: 2,
        ),
      );

      expect(result.hasOptions, isFalse);
      expect(result.failureReason, isNotNull);
      expect(
        result.failureReason,
        contains('No connecting transit route found'),
      );
      expect(
        result.failureReason,
        isNot(contains('exceed the maximum walking distance')),
      );
    },
  );

  testWidgets(
    'RoutesScreen preserves search bar focus and text while reloading filtered routes',
    (tester) async {
      final routes = [
        _makeRoute(id: 'r1', mode: TransportMode.bus, lat: 14.55, lng: 121.05),
        const JeepneyRoute(
          id: 'r2',
          code: 'BGC-18',
          name: 'Route 18 PITX to BGC Market Market',
          origin: 'PITX',
          destination: 'BGC',
          mode: TransportMode.bus,
          notes: null,
          minLat: 14.50,
          maxLat: 14.56,
          minLng: 120.99,
          maxLng: 121.06,
          source: 'OpenStreetMap',
          lastVerified: '2026-12-07',
          isSample: false,
        ),
      ];
      final repo = _MultiModeFakeRepository(routes);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Scaffold(
              body: RoutesScreen(modeFilter: TransportMode.bus, viewportOnly: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fieldFinder = find.byType(TextField);
      await tester.tap(fieldFinder);
      await tester.pump();
      expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);

      await tester.enterText(fieldFinder, 'B');
      await tester.pump();
      expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);
      await tester.enterText(fieldFinder, 'BGC');
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);
      expect(find.text('BGC'), findsOneWidget);
      expect(find.textContaining('PITX to BGC Market Market'), findsOneWidget);
    },
  );

  testWidgets(
    'FormattedChatText formats Markdown #, ##, ### headings and bullets without literal hashtags',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FormattedChatText(
              '### Option 1: BGC P2P\n'
              '- Board **04-P02** at `SM Calamba`\n'
              '---\n'
              '## Summary\n'
              'Total walk is *0.1 km*.',
            ),
          ),
        ),
      );

      expect(find.textContaining('###'), findsNothing);
      expect(find.textContaining('##'), findsNothing);
      expect(find.text('Option 1: BGC P2P'), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
      final h3 = tester.widget<Text>(find.text('Option 1: BGC P2P'));
      expect(h3.style?.fontWeight, FontWeight.w700);
      expect(find.byType(Divider), findsOneWidget);
    },
  );

  test(
    'Dataset and source files have no BiyaheLink references',
    () {
      for (final fileName in ['meta.json', 'places.json', 'jeepney_routes.json']) {
        final content = File('assets/data/$fileName').readAsStringSync();
        expect(
          content.toLowerCase().contains('biyahelink'),
          isFalse,
          reason: '$fileName still mentions BiyaheLink',
        );
      }
      final meta = jsonDecode(File('assets/data/meta.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(meta['source'], contains('OpenStreetMap'));
    },
  );

  testWidgets(
    'Settings Vehicle Routes search finds nationwide routes without limit and Show on Map focuses Explore map',
    (tester) async {
      // >50 routes triggers defaultExploreViewportBounds (Lipa) when query is empty,
      // plus Cebu routes outside Lipa to verify nationwide search & no 60/120 cutoff.
      final routes = <JeepneyRoute>[
        for (var i = 0; i < 65; i++)
          JeepneyRoute(
            id: 'cebu_bus_$i',
            code: 'CEBU-$i',
            name: 'Cebu City Corridor $i',
            origin: 'IT Park',
            destination: 'SM Seaside',
            mode: TransportMode.bus,
            notes: null,
            minLat: 10.3157 + i * 0.001,
            maxLat: 10.3157 + i * 0.001,
            minLng: 123.8854,
            maxLng: 123.8854,
            source: 'OpenStreetMap',
            lastVerified: '2026-12-07',
            isSample: false,
          ),
        const JeepneyRoute(
          id: 'lipa_bus_1',
          code: 'LIPA-1',
          name: 'Lipa Grand Terminal',
          origin: 'Lipa',
          destination: 'Batangas',
          mode: TransportMode.bus,
          notes: null,
          minLat: 13.9411,
          maxLat: 13.9411,
          minLng: 121.1631,
          maxLng: 121.1631,
          source: 'OpenStreetMap',
          lastVerified: '2026-12-07',
          isSample: false,
        ),
      ];
      final repo = _MultiModeFakeRepository(routes);
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [transitRepositoryProvider.overrideWithValue(repo)],
          child: Consumer(
            builder: (context, ref, child) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                home: Builder(
                  builder: (rootContext) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () {
                          ref.read(selectedTabProvider.notifier).setTab(2);
                          Navigator.of(rootContext).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const Scaffold(
                                body: RoutesScreen(modeFilter: TransportMode.bus),
                              ),
                            ),
                          );
                        },
                        child: const Text('Open Routes'),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Routes'));
      await tester.pumpAndSettle();

      // Empty query restricts to Lipa viewport; Cebu is not listed yet.
      expect(find.textContaining('LIPA-1'), findsOneWidget);
      expect(find.textContaining('CEBU-64'), findsNothing);

      // Searching finds all 65 matching Cebu routes nationwide (no limit cutoff).
      await tester.enterText(find.byType(TextField), 'Cebu');
      await tester.pumpAndSettle();
      expect(find.text('Showing 65 matching routes'), findsOneWidget);

      // Tapping Show on Map directly from the route card focuses Explore tab.
      await tester.tap(find.byTooltip('Show on Map').first);
      await tester.pumpAndSettle();

      expect(container.read(selectedTabProvider), 0);
      expect(container.read(exploreUiProvider).selectedMapRouteId, 'cebu_bus_0');
      expect(container.read(exploreUiProvider).mapRouteFocusSeq, 1);
      expect(find.text('Open Routes'), findsOneWidget);

      // Re-open Routes, open RouteDetailScreen, and tap its Show on Map button.
      await tester.tap(find.text('Open Routes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cebu City Corridor 1'));
      await tester.pumpAndSettle();
      expect(find.text('Route Details'), findsOneWidget);
      expect(find.text('Show on Map'), findsOneWidget);

      await tester.tap(find.text('Show on Map'));
      await tester.pumpAndSettle();

      expect(container.read(selectedTabProvider), 0);
      expect(container.read(exploreUiProvider).selectedMapRouteId, 'cebu_bus_1');
      expect(container.read(exploreUiProvider).mapRouteFocusSeq, 2);
      expect(find.text('Open Routes'), findsOneWidget);
    },
  );
}

class _CountingRoadRouteService implements RoadRouteService {
  int calls = 0;
  final _fallback = const HaversineDistanceService();

  @override
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  }) {
    calls++;
    return _fallback.getRoadRoute(
      origin: origin,
      destination: destination,
      profile: profile,
    );
  }
}
