import 'dart:convert';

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
import 'package:sakaysaan/features/explore/explore_providers.dart';
import 'package:sakaysaan/features/fare_estimator/fare_estimator_screen.dart';
import 'package:sakaysaan/features/routes/routes_providers.dart';
import 'package:sakaysaan/features/settings/data_status_screen.dart';
import 'package:sakaysaan/features/settings/settings_screen.dart';

class _MultiModeFakeRepository
    implements TransitRepository, FareRuleQueryableRepository {
  _MultiModeFakeRepository(
    this.routes, {
    this.stopsByRouteId = const <String, List<RouteStop>>{},
  });

  final List<JeepneyRoute> routes;
  final Map<String, List<RouteStop>> stopsByRouteId;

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
    boundingBox: BoundingBox(minLat: 4.5, maxLat: 21.2, minLng: 116.5, maxLng: 127.0),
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
  Future<List<TricycleZone>> getTricycleZones({String? query}) async => const [];

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async => null;

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async => const [];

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

  test('viewport route filtering returns only routes where user is looking', () async {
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
    container.read(exploreUiProvider.notifier).setVisibleMapBounds(
          const BoundingBox(
            minLat: 14.45,
            maxLat: 14.72,
            minLng: 120.90,
            maxLng: 121.10,
          ),
        );

    final manilaVisible = await container.read(visibleMapRoutesProvider.future);
    expect(manilaVisible.map((r) => r.id), ['lrt_manila']);

    final manilaCounts =
        await container.read(visibleRouteCountsByModeProvider.future);
    expect(manilaCounts[TransportMode.lightRail], 1);
    expect(manilaCounts[TransportMode.bus], 0);
    expect(manilaCounts[TransportMode.ferry], 0);

    // Panning map to Cebu -> only Cebu Ferry appears
    container.read(exploreUiProvider.notifier).setVisibleMapBounds(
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
  });

  testWidgets('Settings Locations shows dedicated vehicle directories for all 11 types', (
    tester,
  ) async {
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
  });

  testWidgets('FareEstimatorScreen supports all 11 vehicle types and estimates Ferry fare', (
    tester,
  ) async {
    final repo = _MultiModeFakeRepository(const []);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transitRepositoryProvider.overrideWithValue(repo),
          distanceServiceProvider.overrideWithValue(
            const _StraightLineDistanceService(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: FareEstimatorScreen()),
        ),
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
  });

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
    final store = AssetRouteGeometryStore(
      loadString: (_) async => fakeJson,
    );

    final singleSegs = await store.getRouteSegments('single_route');
    expect(singleSegs, hasLength(1));
    expect(singleSegs.first, hasLength(2));

    final splitSegs = await store.getRouteSegments('split_route');
    expect(splitSegs, hasLength(2));
    expect(splitSegs[0], hasLength(2));
    expect(splitSegs[1], hasLength(2));
  });

  testWidgets('Settings Personal includes budget, preferred transport, money/speed slider, and primary Fare Estimator', (
    tester,
  ) async {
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
  });

  test('AssistantToolbox planTrip respects Personal budget and preferred mode', () async {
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
      readCommutePreferences: () => const CommutePreferences(maxBudgetPhp: 5.0),
    );
    final blocked = await tightToolbox.planTrip(
      origin: const LatLng(13.94, 121.15),
      destination: const LatLng(13.96, 121.16),
      maxWalkingKm: 0.5,
    );
    expect(blocked.success, isFalse);
    expect(blocked.errorMessage, contains('budget'));
  });

  testWidgets('DataStatusScreen shows app version, bounds, and vehicle breakdown, and Settings Help opens commuter guide', (
    tester,
  ) async {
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
    expect(find.text('Stop-Based vs. Flexible Jeepney Boarding'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Personalize Budget, Modes & AI'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Personalize Budget, Modes & AI'), findsOneWidget);
  });

  test(
    'Stop-based non-jeepneys reject mid-polyline boarding while jeepneys allow corridor hailing',
    () async {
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
        repository: _MultiModeFakeRepository([busRoute], stopsByRouteId: stopsMap),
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
        repository: _MultiModeFakeRepository(
          [busRoute, jeepRoute],
          stopsByRouteId: stopsMap,
        ),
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
    },
  );

  test(
    'Trip planner & AI toolbox cap results at 5 with preferred modes first and updated prompts',
    () async {
      // Origin (13.940, 121.150) -> Dest (13.980, 121.150) (~4.44 km).
      // Shifting endpoints inward by delta shrinks ride length & fare while
      // increasing walking distance, making every route Pareto non-dominated.
      final specs = <({String id, String code, TransportMode mode, double delta})>[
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
        readCommutePreferences: () => const CommutePreferences(
          preferredModes: {TransportMode.bus},
        ),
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
    },
  );
}
