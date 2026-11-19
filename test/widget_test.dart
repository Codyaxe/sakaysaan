import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakaysaan/app.dart';
import 'package:sakaysaan/core/constants/app_strings.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';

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
          latitude: 0.1,
          longitude: 0.1,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: isSample,
        ),
        Place(
          id: 'p2',
          name: 'Test Place B',
          category: null,
          latitude: null,
          longitude: null,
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
  Future<List<RouteStop>> getRouteStops(String routeId) async => const [];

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
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async =>
      getPlaces();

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
          'route_stops': 0,
          'tricycle_zones': 1,
          'tricycle_zone_places': 2,
          'fare_rules': 0,
          'fixed_fares': 0,
          'fare_history': 1,
          'travel_time_rules': 0,
        },
        routesWithZeroStops: 1,
        placesLackingCoordinates: 1,
        oldestLastVerified: '2026-01-01',
        hasSampleData: isSample,
      );
}

void main() {
  testWidgets('renders 5 bottom navigation tabs and shows sample banner', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transitRepositoryProvider.overrideWithValue(
            _FakeTransitRepository(isSample: true),
          ),
        ],
        child: const SakaySaanApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Routes'), findsOneWidget);
    expect(find.text('Tricycles'), findsOneWidget);
    expect(find.text('Fares'), findsOneWidget);
    expect(find.text('Assistant'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);

    expect(find.text(AppStrings.sampleDataBanner), findsWidgets);
  });

  testWidgets('hides sample banner when records are not sample', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transitRepositoryProvider.overrideWithValue(
            _FakeTransitRepository(isSample: false),
          ),
        ],
        child: const SakaySaanApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sampleDataBanner), findsNothing);
  });

  testWidgets('assistant stub returns coming soon and data status opens', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transitRepositoryProvider.overrideWithValue(
            _FakeTransitRepository(isSample: true),
          ),
        ],
        child: const SakaySaanApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Assistant tab and send a message
    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'How much is the fare?');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsOneWidget);

    // Open Settings -> Data Status
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Status'));
    await tester.pumpAndSettle();

    expect(find.text('Routes with zero stops'), findsOneWidget);
    expect(find.text('Places lacking coordinates'), findsOneWidget);
    expect(find.text('Oldest last_verified date'), findsOneWidget);
    expect(find.text('2026-01-01'), findsOneWidget);
  });
}
