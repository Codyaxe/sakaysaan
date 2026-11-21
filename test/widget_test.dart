import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/app.dart';
import 'package:sakaysaan/core/constants/app_strings.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/location_service.dart';
import 'package:sakaysaan/features/explore/explore_providers.dart';

class _TestMemoryTileProvider extends TileProvider {
  // 1x1 transparent PNG bytes.
  static final _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPng);
  }
}

class _FakeTransitRepository implements TransitRepository {
  _FakeTransitRepository({required this.isSample});

  final bool isSample;

  @override
  Future<DataMeta?> getMeta() async => DataMeta(
        dataVersion: 'test-1',
        boundingBox: const BoundingBox(
          minLat: 0,
          maxLat: 1,
          minLng: 0,
          maxLng: 1,
        ),
        source: 'test',
        lastVerified: '2026-01-01',
        isSample: isSample,
      );

  @override
  Future<List<Place>> getPlaces() async => [
        Place(
          id: 'p1',
          name: 'Test Place A',
          category: 'test',
          latitude: 0.48,
          longitude: 0.48,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
        Place(
          id: 'p2',
          name: 'Test Place B',
          category: null,
          latitude: 0.52,
          longitude: 0.52,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
      ];

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async => [
        JeepneyRoute(
          id: 'r1',
          code: 'TEST-01',
          name: 'Test Route',
          origin: 'Test Place A',
          destination: 'Test Place B',
          notes: null,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
      ];

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async {
    final routes = await getJeepneyRoutes();
    return routes.where((r) => r.id == routeId).firstOrNull;
  }

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async => [
        RouteStop(
          id: 's1',
          routeId: routeId,
          stopOrder: 1,
          stopName: 'Stop 1',
          latitude: 0.48,
          longitude: 0.48,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
        RouteStop(
          id: 's2',
          routeId: routeId,
          stopOrder: 2,
          stopName: 'Stop 2',
          latitude: 0.52,
          longitude: 0.52,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
      ];

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async => [
        TricycleZone(
          id: 'z1',
          name: 'Test Zone',
          description: null,
          boundaryNotes: null,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
      ];

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async {
    final zones = await getTricycleZones();
    return zones.where((z) => z.id == zoneId).firstOrNull;
  }

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async => [
        (await getPlaces()).first,
      ];

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async =>
      null;

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async => null;

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async => null;

  @override
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async => [
        FareHistoryItem(
          id: 'fh1',
          mode: TransportMode.jeepney,
          oldFare: 9.0,
          newFare: 10.0,
          effectiveDate: '2026-01-15',
          announcementText: 'Test notice',
          source: 'test',
          lastVerified: '2026-01-15',
          isSample: isSample,
        ),
      ];

  @override
  Future<DataStatusSummary> getDataStatusSummary() async => DataStatusSummary(
        dataVersion: 'test-1',
        tableCounts: const {
          'places': 2,
          'jeepney_routes': 1,
          'route_stops': 2,
          'tricycle_zones': 1,
          'tricycle_zone_places': 1,
          'fare_rules': 0,
          'fixed_fares': 0,
          'fare_history': 1,
          'travel_time_rules': 0,
        },
        routesWithZeroStops: 0,
        placesLackingCoordinates: 0,
        oldestLastVerified: '2026-01-01',
        hasSampleData: isSample,
      );
}

class _FakeLocationService implements LocationService {
  const _FakeLocationService({
    this.result = const LocationFetchResult(
      status: LocationFetchStatus.ok,
      coordinate: LatLng(0.5, 0.5),
    ),
  });

  final LocationFetchResult result;

  @override
  Future<LocationFetchResult> getCurrentLocation() async => result;

  @override
  Future<void> startNavigationUpdates(
    void Function(LocationFetchResult result) onUpdate,
  ) async {}

  @override
  Future<void> stopNavigationUpdates() async {}
}

class _FakeRoadRouteService implements RoadRouteService {
  final List<String> requestedProfiles = [];

  @override
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  }) async {
    requestedProfiles.add(profile);
    if (profile == 'foot-walking') {
      return RoadRouteResult(
        points: [
          origin,
          LatLng(
            (origin.latitude + destination.latitude) / 2 - 0.002,
            (origin.longitude + destination.longitude) / 2,
          ),
          LatLng(
            (origin.latitude + destination.latitude) / 2 + 0.002,
            (origin.longitude + destination.longitude) / 2,
          ),
          destination,
        ],
        isRoadRouted: true,
      );
    }
    return RoadRouteResult(
      points: [
        origin,
        LatLng(
          (origin.latitude + destination.latitude) / 2,
          (origin.longitude + destination.longitude) / 2 + 0.003,
        ),
        destination,
      ],
      isRoadRouted: true,
    );
  }
}

class _FakeGeocodingService implements GeocodingService {
  final List<String> queries = [];

  @override
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  }) async {
    queries.add(query);
    if (query.toLowerCase().contains('sm')) {
      return const GeocodingSearchResult(
        places: [
          Place(
            id: 'ors_sm_lipa',
            name: 'SM City Lipa',
            category: 'SM City Lipa, BT, Philippines',
            latitude: 13.953825,
            longitude: 121.164025,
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

Widget _buildTestApp({
  required bool isSample,
  LocationService locationService = const _FakeLocationService(),
  RoadRouteService roadRouteService = const HaversineDistanceService(),
  GeocodingService geocodingService = const NoOpGeocodingService(),
}) {
  return ProviderScope(
    overrides: [
      transitRepositoryProvider.overrideWithValue(
        _FakeTransitRepository(isSample: isSample),
      ),
      mapTileProviderProvider.overrideWithValue(_TestMemoryTileProvider()),
      locationServiceProvider.overrideWithValue(locationService),
      roadRouteServiceProvider.overrideWithValue(roadRouteService),
      geocodingServiceProvider.overrideWithValue(geocodingService),
    ],
    child: const SakaySaanApp(),
  );
}

void main() {
  testWidgets(
    'renders Figma 3-tab shell, flutter_map with OSM attribution, and sample banner',
    (tester) async {
      await tester.pumpWidget(_buildTestApp(isSample: true));
      await tester.pumpAndSettle();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('OpenStreetMap contributors'), findsOneWidget);
      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Bookmarks'), findsWidgets);
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Where do you want to go?'), findsOneWidget);
      expect(find.text(AppStrings.sampleDataBanner), findsWidgets);
    },
  );

  testWidgets('hides sample banner when records are not sample', (
    tester,
  ) async {
    await tester.pumpWidget(_buildTestApp(isSample: false));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sampleDataBanner), findsNothing);
  });

  testWidgets(
    'explore search -> destination selected -> bookmark & navigation preview',
    (tester) async {
      await tester.pumpWidget(_buildTestApp(isSample: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Where do you want to go?'));
      await tester.pumpAndSettle();
      expect(find.text('Places & Recent Searches'), findsOneWidget);
      expect(find.text('Search by route'), findsOneWidget);

      await tester.tap(find.text('Test Place A').last);
      await tester.pumpAndSettle();
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Jeepney'), findsOneWidget);

      await tester.tap(find.byTooltip('Bookmark place'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bookmarks').last);
      await tester.pumpAndSettle();
      expect(find.text('Saved Destination'), findsOneWidget);

      await tester.tap(find.text('Explore').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Ride 1'), findsOneWidget);
      expect(find.text('Board at Current Location'), findsOneWidget);
      expect(find.text('Start Navigation'), findsOneWidget);

      final navContainer = ProviderScope.containerOf(
        tester.element(find.byType(FlutterMap)),
      );
      expect(
        navContainer.read(exploreUiProvider).routeCoordinates.length,
        greaterThanOrEqualTo(2),
      );

      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();
      expect(find.text('Stop navigation'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('active_navigation_trip_sheet')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'empty bookmarks -> Find a Place, AI Assistant sheet, and Settings -> Data Status',
    (tester) async {
      await tester.pumpWidget(_buildTestApp(isSample: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bookmarks').last);
      await tester.pumpAndSettle();
      expect(find.text('No Data Yet'), findsOneWidget);
      expect(find.text('Find a Place'), findsOneWidget);

      await tester.tap(find.text('Find a Place'));
      await tester.pumpAndSettle();
      expect(find.text('Places & Recent Searches'), findsOneWidget);

      await tester.tap(find.byTooltip('Ask SakaySaan AI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('SakaySaan AI'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask the AI where do you want to go?'),
        'How much is the fare?',
      );
      await tester.tap(find.byIcon(Icons.send_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Coming soon'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Locations'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('About SakaySaan'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('About SakaySaan'), findsOneWidget);
      await tester.tap(find.text('About SakaySaan'));
      await tester.pumpAndSettle();
      expect(find.text('Routes with zero stops'), findsOneWidget);
      expect(find.text('Places lacking coordinates'), findsOneWidget);
      expect(find.text('Oldest last_verified date'), findsOneWidget);
    },
  );

  testWidgets(
    'selecting jeepney route & tricycle zone layers updates map polylines & markers',
    (tester) async {
      await tester.pumpWidget(_buildTestApp(isSample: true));
      await tester.pumpAndSettle();

      // Select jeepney route layer
      await tester.tap(find.text('Jeepney Route'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TEST-01 • Test Route'));
      await tester.pumpAndSettle();
      expect(find.text('Route: TEST-01'), findsOneWidget);

      // Select tricycle zone layer
      await tester.tap(find.text('Tricycle Zone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Zone'));
      await tester.pumpAndSettle();
      expect(find.text('Zone: Test Zone'), findsOneWidget);
    },
  );

  testWidgets(
    'long-press on map drops pin, previews route, shows Create stop and Navigate (no Estimate), and chains next leg',
    (tester) async {
      await tester.pumpWidget(_buildTestApp(isSample: true));
      await tester.pumpAndSettle();

      await tester.longPressAt(const Offset(200, 260));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.location_on), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Estimate'), findsNothing);
      expect(find.text('Jeepney'), findsOneWidget);
      expect(find.text('Tricycle'), findsOneWidget);
      expect(find.text('Walk'), findsOneWidget);
      expect(find.text('TEST-01 • Test Route'), findsOneWidget);

      await tester.longPressAt(const Offset(320, 410));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.location_on), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Estimate'), findsNothing);

      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create stop'));
      await tester.pumpAndSettle();

      await tester.longPressAt(const Offset(360, 220));
      await tester.pumpAndSettle();
      expect(find.textContaining('Leg 2'), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Estimate'), findsNothing);

      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Ride 1'), findsOneWidget);
      expect(find.text('Start Navigation'), findsOneWidget);
      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();
      expect(find.text('Stop navigation'), findsOneWidget);
    },
  );

  testWidgets('handles GPS permission denied banner gracefully', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        isSample: true,
        locationService: const _FakeLocationService(
          result: LocationFetchResult(
            status: LocationFetchStatus.permissionDenied,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Location permission denied'), findsOneWidget);
    expect(find.text('Enable'), findsOneWidget);
  });

  testWidgets(
    'long-press fetches road-snapped polyline and updates profile on Walk switch',
    (tester) async {
      final fakeRoadService = _FakeRoadRouteService();
      await tester.pumpWidget(
        _buildTestApp(
          isSample: true,
          roadRouteService: fakeRoadService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPressAt(const Offset(200, 260));
      await tester.pumpAndSettle();

      expect(fakeRoadService.requestedProfiles, ['driving-car']);
      final mapContext = tester.element(find.byType(FlutterMap));
      final container = ProviderScope.containerOf(mapContext);
      expect(container.read(exploreUiProvider).routeCoordinates, hasLength(3));

      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();

      expect(
        fakeRoadService.requestedProfiles,
        ['driving-car', 'foot-walking'],
      );
      expect(container.read(exploreUiProvider).routeCoordinates, hasLength(4));
    },
  );

  testWidgets(
    'live place search queries geocoder and moves map camera to selected result',
    (tester) async {
      final fakeGeocoder = _FakeGeocodingService();
      await tester.pumpWidget(
        _buildTestApp(
          isSample: false,
          geocodingService: fakeGeocoder,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Where do you want to go?'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'SM City');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(fakeGeocoder.queries, ['SM City']);
      expect(find.text('SM City Lipa'), findsOneWidget);

      await tester.tap(find.text('SM City Lipa'));
      await tester.pumpAndSettle();

      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final cameraCenter = mapWidget.mapController!.camera.center;
      expect(cameraCenter.latitude, closeTo(13.953825, 0.0001));
      expect(cameraCenter.longitude, closeTo(121.164025, 0.0001));
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);

      // Reopen search -> previously selected searched place appears in Recent Searches
      await tester.tap(find.text('Where do you want to go?'));
      await tester.pumpAndSettle();
      expect(find.text('SM City Lipa'), findsWidgets);
      expect(find.byIcon(Icons.access_time), findsOneWidget);

      // Select recent search -> single tap on Create stop immediately adds Stop 1 on map
      await tester.tap(find.text('SM City Lipa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create stop'));
      await tester.pumpAndSettle();
      expect(find.text('SM City Lipa'), findsOneWidget);
      expect(find.text('Trip (1 stop)'), findsOneWidget);
    },
  );
}
