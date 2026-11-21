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
  testWidgets('renders Figma 3-tab shell and sample data banner', (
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

    expect(find.text('Explore'), findsOneWidget);
    expect(find.text('Bookmarks'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Where do you want to go?'), findsOneWidget);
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

  testWidgets(
    'explore search -> destination selected -> bookmark & navigation preview',
    (tester) async {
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

      // Open Search dropdown
      await tester.tap(find.text('Where do you want to go?'));
      await tester.pumpAndSettle();
      expect(find.text('Places & Recent Searches'), findsOneWidget);
      expect(find.text('Search by route'), findsOneWidget);

      // Select place from search dropdown
      await tester.tap(find.text('Test Place A').last);
      await tester.pumpAndSettle();
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Jeepney'), findsOneWidget);

      // Bookmark it, then inspect Bookmarks tab
      await tester.tap(find.byTooltip('Bookmark place'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bookmarks').last);
      await tester.pumpAndSettle();
      expect(find.text('Saved Destination'), findsOneWidget);

      // Return to Explore and open Navigation Preview
      await tester.tap(find.text('Explore').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Ride 1'), findsOneWidget);
      expect(find.text('Start Navigation'), findsOneWidget);
    },
  );

  testWidgets(
    'empty bookmarks -> Find a Place, AI Assistant sheet, and Settings -> Data Status',
    (tester) async {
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

      // Empty Bookmarks screen
      await tester.tap(find.text('Bookmarks').last);
      await tester.pumpAndSettle();
      expect(find.text('No Data Yet'), findsOneWidget);
      expect(find.text('Find a Place'), findsOneWidget);

      // Tap Find a Place -> returns to Explore search
      await tester.tap(find.text('Find a Place'));
      await tester.pumpAndSettle();
      expect(find.text('Places & Recent Searches'), findsOneWidget);

      // Open AI Assistant sheet from FAB (slides up & runs flowing gradient)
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

      // Close AI sheet so repeating gradient controller is disposed
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Open Settings -> About SakaySaan -> Data Status
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Locations'), findsOneWidget);
      expect(find.text('About SakaySaan'), findsOneWidget);
      await tester.tap(find.text('About SakaySaan'));
      await tester.pumpAndSettle();
      expect(find.text('Routes with zero stops'), findsOneWidget);
      expect(find.text('Places lacking coordinates'), findsOneWidget);
      expect(find.text('Oldest last_verified date'), findsOneWidget);
    },
  );

  testWidgets(
    'long-press on map drops pin, previews route, shows Create stop (no Estimate), and chains next leg from confirmed stop',
    (tester) async {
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

      // First long-press on the map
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

      // Second long-press before confirming replaces the old pin and preview
      await tester.longPressAt(const Offset(320, 410));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.location_on), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Estimate'), findsNothing);

      // Choose Walk and confirm the stop
      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create stop'));
      await tester.pumpAndSettle();

      // Next long-press starts Leg 2 from that confirmed stop
      await tester.longPressAt(const Offset(360, 220));
      await tester.pumpAndSettle();
      expect(find.textContaining('Leg 2'), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Estimate'), findsNothing);

      // Tapping Navigate opens Navigation Preview with Start Navigation
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Start Navigation'), findsOneWidget);
    },
  );
}
