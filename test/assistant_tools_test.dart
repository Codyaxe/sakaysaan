import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/data/services/asset_route_geometry_store.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';
import 'package:sakaysaan/domain/services/assistant_tools.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/fare_calculator.dart';
import 'package:sakaysaan/domain/services/location_service.dart';
import 'package:sakaysaan/domain/services/trip_planner_service.dart';
import 'package:sakaysaan/features/assistant/assistant_providers.dart';
import 'package:sakaysaan/features/explore/explore_providers.dart';

class _TestTransitRepository implements TransitRepository {
  @override
  Future<DataMeta?> getMeta() async => const DataMeta(
        dataVersion: 'test-1',
        boundingBox: BoundingBox(
          minLat: 13.8,
          maxLat: 14.6,
          minLng: 120.9,
          maxLng: 121.3,
        ),
        source: 'test',
        lastVerified: '2026-01-01',
        isSample: false,
      );

  @override
  Future<List<Place>> getPlaces() async => const [
        Place(
          id: 'sm_lipa',
          name: 'SM City Lipa',
          category: 'Mall',
          latitude: 13.9565,
          longitude: 121.1636,
          source: 'Local dataset',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
        Place(
          id: 'robinsons_lipa',
          name: 'Robinsons Place Lipa',
          category: 'Mall',
          latitude: 13.9410,
          longitude: 121.1510,
          source: 'Local dataset',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
        Place(
          id: 'no_coords_place',
          name: 'Missing Coordinates Place',
          category: null,
          latitude: null,
          longitude: null,
          source: 'Local dataset',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async => const [
        JeepneyRoute(
          id: 'r_lipa_highway',
          code: 'LIPA-01',
          name: 'Lipa National Highway',
          origin: 'Robinsons Place Lipa',
          destination: 'SM City Lipa',
          notes: null,
          source: 'LTFRB sample',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async {
    final routes = await getJeepneyRoutes();
    return routes.where((r) => r.id == routeId).firstOrNull;
  }

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async {
    if (routeId != 'r_lipa_highway') return const [];
    return const [
      RouteStop(
        id: 'stop_rob',
        routeId: 'r_lipa_highway',
        stopOrder: 1,
        stopName: 'Robinsons Lipa Stop',
        latitude: 13.9415,
        longitude: 121.1515,
        source: 'LTFRB sample',
        lastVerified: '2026-01-01',
        isSample: false,
      ),
      RouteStop(
        id: 'stop_palengke',
        routeId: 'r_lipa_highway',
        stopOrder: 2,
        stopName: 'Lipa Public Market',
        latitude: 13.9485,
        longitude: 121.1585,
        source: 'LTFRB sample',
        lastVerified: '2026-01-01',
        isSample: false,
      ),
      RouteStop(
        id: 'stop_sm',
        routeId: 'r_lipa_highway',
        stopOrder: 3,
        stopName: 'SM City Lipa Terminal',
        latitude: 13.9562,
        longitude: 121.1633,
        source: 'LTFRB sample',
        lastVerified: '2026-01-01',
        isSample: false,
      ),
    ];
  }

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async => const [
        TricycleZone(
          id: 'toda_robinsons',
          name: 'Robinsons Marawoy TODA',
          description: 'Tricycle service around Robinsons and Marawoy.',
          boundaryNotes: 'Within Lipa City Marawoy area',
          source: 'City TODA registry',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async {
    final zones = await getTricycleZones();
    return zones.where((z) => z.id == zoneId).firstOrNull;
  }

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async {
    if (zoneId != 'toda_robinsons') return const [];
    return const [
      Place(
        id: 'robinsons_lipa',
        name: 'Robinsons Place Lipa',
        category: 'Mall',
        latitude: 13.9410,
        longitude: 121.1510,
        source: 'Local dataset',
        lastVerified: '2026-01-01',
        isSample: false,
      ),
    ];
  }

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async => null;

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async {
    if (mode == TransportMode.jeepney) {
      return FareCalculator.defaultJeepneyRule;
    }
    return FareCalculator.defaultTricycleRule;
  }

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async {
    return TravelTimeRule(
      id: 'tt_${mode.value}',
      mode: mode,
      avgSpeedKmh: mode == TransportMode.jeepney ? 20.0 : 15.0,
      notes: null,
      source: 'test',
      lastVerified: '2026-01-01',
      isSample: false,
    );
  }

  @override
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async => const [];

  @override
  Future<DataStatusSummary> getDataStatusSummary() async {
    return const DataStatusSummary(
      dataVersion: 'test-1',
      tableCounts: {'places': 3, 'jeepney_routes': 1},
      routesWithZeroStops: 0,
      placesLackingCoordinates: 1,
      oldestLastVerified: '2026-01-01',
      hasSampleData: false,
    );
  }
}

class _StubGeocodingService implements GeocodingService {
  @override
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.contains('paranaque')) {
      return const GeocodingSearchResult(
        places: [
          Place(
            id: 'ors_paranaque_hall',
            name: 'Paranaque City Hall',
            category: 'Government Office, Paranaque',
            latitude: 14.4793,
            longitude: 121.0198,
            source: 'OpenRouteService',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
        ],
      );
    }
    if (normalized.contains('sm')) {
      return const GeocodingSearchResult(
        places: [
          // Duplicate of local SM City Lipa coordinate -> should deduplicate
          Place(
            id: 'ors_sm_lipa_dup',
            name: 'SM City Lipa',
            category: 'Shopping Mall',
            latitude: 13.95651,
            longitude: 121.16361,
            source: 'OpenRouteService',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
          Place(
            id: 'ors_sm_mall_asia',
            name: 'SM Mall of Asia',
            category: 'Pasay',
            latitude: 14.5351,
            longitude: 120.9822,
            source: 'OpenRouteService',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
        ],
      );
    }
    return const GeocodingSearchResult(places: []);
  }
}

class _StubLocationService extends LocationService {
  const _StubLocationService();

  @override
  Future<LocationFetchResult> getCurrentLocation() async =>
      const LocationFetchResult(
        status: LocationFetchStatus.ok,
        coordinate: LatLng(13.9410, 121.1510),
      );
}

void main() {
  test('Gemini tool definitions declare get_user_location, search_place, plan_trip, and load_trip_on_map', () {
    final declarations = AssistantToolbox.geminiFunctionDeclarations;
    expect(declarations.map((d) => d['name']), [
      'get_user_location',
      'search_place',
      'plan_trip',
      'load_trip_on_map',
    ]);
    for (final decl in declarations) {
      expect(decl['description'], isA<String>());
      expect((decl['description'] as String).isNotEmpty, isTrue);
      expect(decl['parameters'], isA<Map<String, dynamic>>());
    }
  });

  test('get_user_location returns live/cached GPS coordinates or clear unavailable error', () async {
    final repo = _TestTransitRepository();
    final unavailableToolbox = AssistantToolbox(
      repository: repo,
      geocodingService: _StubGeocodingService(),
      tripPlannerService: DefaultTripPlannerService(
        repository: repo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      ),
    );
    final unavail = await unavailableToolbox.execute(
      const AssistantToolCall(name: 'get_user_location'),
    );
    expect(unavail.success, isFalse);
    expect(unavail.data['available'], isFalse);

    final liveToolbox = AssistantToolbox(
      repository: repo,
      geocodingService: _StubGeocodingService(),
      tripPlannerService: DefaultTripPlannerService(
        repository: repo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      ),
      fetchUserLocation: () async => const LatLng(13.9410, 121.1510),
    );
    final loc = await liveToolbox.execute(
      const AssistantToolCall(name: 'get_user_location'),
    );
    expect(loc.success, isTrue);
    expect(loc.data['available'], isTrue);
    expect(loc.data['latitude'], 13.9410);
    expect(loc.data['longitude'], 121.1510);
    expect(loc.citations, contains('User GPS location'));
  });

  test('search_place resolves local & geocoded place names to coordinates without duplicates', () async {
    final toolbox = AssistantToolbox(
      repository: _TestTransitRepository(),
      geocodingService: _StubGeocodingService(),
      tripPlannerService: DefaultTripPlannerService(
        repository: _TestTransitRepository(),
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      ),
    );

    final smRes = await toolbox.execute(
      const AssistantToolCall(name: 'search_place', arguments: {'query': 'SM'}),
    );
    expect(smRes.success, isTrue);
    final smMatches = smRes.data['matches'] as List<dynamic>;
    expect(smMatches, hasLength(2));
    expect((smMatches.first as Map<String, dynamic>)['name'], 'SM City Lipa');
    expect((smMatches.first as Map<String, dynamic>)['latitude'], 13.9565);
    expect((smMatches[1] as Map<String, dynamic>)['name'], 'SM Mall of Asia');

    final paranaqueRes = await toolbox.execute(
      const AssistantToolCall(
        name: 'search_place',
        arguments: {'query': 'Paranaque city hall'},
      ),
    );
    expect(paranaqueRes.success, isTrue);
    final pMatches = paranaqueRes.data['matches'] as List<dynamic>;
    expect(pMatches, hasLength(1));
    final first = pMatches.first as Map<String, dynamic>;
    expect(first['name'], 'Paranaque City Hall');
    expect(first['latitude'], 14.4793);
    expect(first['longitude'], 121.0198);

    final emptyRes = await toolbox.searchPlace(query: '   ');
    expect(emptyRes.success, isFalse);
  });

  test('plan_trip returns jeepney options, enforces walking/budget constraints, and cites records', () async {
    final repo = _TestTransitRepository();
    final planner = DefaultTripPlannerService(
      repository: repo,
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
    );
    final toolbox = AssistantToolbox(
      repository: repo,
      geocodingService: _StubGeocodingService(),
      tripPlannerService: planner,
    );

    final result = await toolbox.execute(
      const AssistantToolCall(
        name: 'plan_trip',
        arguments: {
          'origin_lat': 13.9410,
          'origin_lng': 121.1510,
          'origin_name': 'Robinsons Place Lipa',
          'destination_lat': 13.9565,
          'destination_lng': 121.1636,
          'destination_name': 'SM City Lipa',
          'preference': 'cheapest',
          'max_walking_km': 0.5,
        },
      ),
    );

    expect(result.success, isTrue);
    final options = result.data['options'] as List<dynamic>;
    expect(options, isNotEmpty);
    final firstOpt = options.first as Map<String, dynamic>;
    final legs = firstOpt['legs'] as List<dynamic>;
    expect(
      legs.any((l) => (l as Map<String, dynamic>)['mode'] == 'jeepney'),
      isTrue,
    );
    expect(firstOpt['total_fare_php'], closeTo(14.0, 0.01));
    expect(result.citations, isNotEmpty);

    // Budget below jeepney base fare + walking limit too tight for walk-only
    final impossible = await toolbox.planTrip(
      origin: const LatLng(13.9410, 121.1510),
      destination: const LatLng(13.9565, 121.1636),
      maxWalkingKm: 0.5,
      maxBudgetPhp: 5.0,
    );
    expect(impossible.success, isFalse);
    expect(impossible.errorMessage, contains('budget'));
  });

  test('load_trip_on_map loads chosen plan_trip option into ExploreUiNotifier and switches to map tab', () async {
    final container = ProviderContainer(
      overrides: [
        transitRepositoryProvider.overrideWithValue(_TestTransitRepository()),
        geocodingServiceProvider.overrideWithValue(_StubGeocodingService()),
        roadRouteServiceProvider.overrideWithValue(
          const HaversineDistanceService(),
        ),
        distanceServiceProvider.overrideWithValue(
          const HaversineDistanceService(),
        ),
        locationServiceProvider.overrideWithValue(const _StubLocationService()),
      ],
    );
    addTearDown(container.dispose);

    // Simulate user starting on Bookmarks/other tab before asking assistant
    container.read(selectedTabProvider.notifier).setTab(1);
    final toolbox = container.read(assistantToolboxProvider);

    final planResult = await toolbox.execute(
      const AssistantToolCall(
        name: 'plan_trip',
        arguments: {
          'origin_lat': 13.9410,
          'origin_lng': 121.1510,
          'origin_name': 'Robinsons Place Lipa',
          'destination_lat': 13.9565,
          'destination_lng': 121.1636,
          'destination_name': 'SM City Lipa',
          'max_walking_km': 0.5,
        },
      ),
    );
    expect(planResult.success, isTrue);
    final options = planResult.data['options'] as List<dynamic>;
    final optionId = (options.first as Map<String, dynamic>)['option_id'] as String;

    final loadResult = await toolbox.execute(
      AssistantToolCall(
        name: 'load_trip_on_map',
        arguments: {'option_id': optionId},
      ),
    );
    expect(loadResult.success, isTrue);
    expect(loadResult.data['loaded'], isTrue);

    final uiState = container.read(exploreUiProvider);
    expect(uiState.createdStops, isNotEmpty);
    expect(uiState.tripOriginPlace?.name, 'Robinsons Place Lipa');
    expect(uiState.createdStops.last.place.name, 'SM City Lipa');
    expect(uiState.selectionKind, TripSelectionKind.entireRoute);
    expect(uiState.sheetMode, ExploreSheetMode.entireRoute);
    expect(container.read(selectedTabProvider), 0);

    // User can immediately save the loaded trip
    final saved = container
        .read(exploreUiProvider.notifier)
        .buildSavedTrip(id: 'trip_1', name: 'AI Planned Trip');
    expect(saved, isNotNull);
    expect(saved!.stops, hasLength(uiState.createdStops.length));
  });

  test('pass-by corridor algorithm picks passing jeepney near Tambo to SM City Lipa instead of walking to Robinsons -> Calamba', () async {
    final routesRaw =
        jsonDecode(File('assets/data/jeepney_routes.json').readAsStringSync())
            as List<dynamic>;
    final stopsRaw =
        jsonDecode(File('assets/data/route_stops.json').readAsStringSync())
            as List<dynamic>;

    final routes = [
      for (final r in routesRaw.cast<Map<String, dynamic>>())
        JeepneyRoute(
          id: r['id'] as String,
          code: r['code'] as String,
          name: r['name'] as String,
          origin: r['origin'] as String,
          destination: r['destination'] as String,
          mode: TransportMode.tryParse(r['mode'] as String?) ??
              TransportMode.jeepney,
          minLat: (r['min_lat'] as num?)?.toDouble(),
          maxLat: (r['max_lat'] as num?)?.toDouble(),
          minLng: (r['min_lng'] as num?)?.toDouble(),
          maxLng: (r['max_lng'] as num?)?.toDouble(),
          notes: r['notes'] as String?,
          source: r['source'] as String,
          lastVerified: r['last_verified'] as String,
          isSample: r['is_sample'] == true,
        ),
    ];
    final stops = [
      for (final s in stopsRaw.cast<Map<String, dynamic>>())
        RouteStop(
          id: s['id'] as String,
          routeId: s['route_id'] as String,
          stopOrder: (s['stop_order'] as num).toInt(),
          stopName: s['stop_name'] as String,
          latitude: (s['latitude'] as num?)?.toDouble(),
          longitude: (s['longitude'] as num?)?.toDouble(),
          source: s['source'] as String?,
          lastVerified: s['last_verified'] as String?,
          isSample: s['is_sample'] == true,
        ),
    ];

    final repo = _AssetsBackedRepo(routes: routes, stops: stops);
    final geometryStore = AssetRouteGeometryStore(
      loadString: (path) async => File(path).readAsStringSync(),
    );
    final planner = DefaultTripPlannerService(
      repository: repo,
      roadRouteService: const HaversineDistanceService(),
      fareCalculator: const FareCalculator(),
      routeGeometryStore: geometryStore,
    );

    // Inside Tambo (~160m off Ayala Highway, ~450m away from Tambo Exit stop!) -> SM City Lipa:
    // Commuter should walk straight out to the highway (~160m), NOT back to Tambo Exit stop (~450m)
    // and NOT to Robinsons (~1.1km)!
    final result = await planner.planTrip(
      const TripPlanRequest(
        origin: LatLng(13.9400, 121.1440),
        originName: 'Inside Tambo',
        destination: LatLng(13.953345, 121.162789),
        destinationName: 'SM City Lipa',
        preference: TripPreference.balanced,
      ),
    );

    expect(result.hasOptions, isTrue);
    final top = result.options.first;
    // Direct walk out to Ayala Highway is ~160m (well under 0.25km vs 450m to Tambo Exit stop)
    expect(top.walkingDistanceKm, lessThan(0.25));
    final jeepLegs =
        top.legs.where((l) => l.mode == PlannedLegMode.jeepney).toList();
    expect(jeepLegs, isNotEmpty);
    // Must strictly follow GPX Start->End direction: Batangas City-Lipa City Route goes Tambo -> SM City Lipa,
    // whereas Lipa City - Lobo starts at SM City Lipa -> Lobo and must NOT be reversed/suggested.
    expect(jeepLegs.first.jeepneyRoute!.code, 'BATANGAS-LIPA');
    for (final opt in result.options) {
      for (final leg in opt.legs) {
        if (leg.mode == PlannedLegMode.jeepney) {
          expect(leg.jeepneyRoute?.code, isNot('LIPA-LOBO'));
        }
      }
    }
    // Jeepney leg uses the actual sliced GPX highway geometry (multi-vertex road curve)
    expect(jeepLegs.first.polyline.length, greaterThan(2));
    // Boarding point is projected onto the highway right north of the user (~121.144),
    // NOT snapped back to Tambo Exit (121.1403)
    expect(jeepLegs.first.from.longitude, greaterThan(121.142));
  });
}

class _AssetsBackedRepo extends _TestTransitRepository {
  _AssetsBackedRepo({required this.routes, required this.stops});

  final List<JeepneyRoute> routes;
  final List<RouteStop> stops;

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async => routes;

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async {
    return stops.where((s) => s.routeId == routeId).toList()
      ..sort((a, b) => a.stopOrder.compareTo(b.stopOrder));
  }
}
