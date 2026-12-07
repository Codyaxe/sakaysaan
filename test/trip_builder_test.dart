import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/app.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/data/services/saved_trip_store.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/location_service.dart';
import 'package:sakaysaan/features/explore/explore_providers.dart';

class _TestMemoryTileProvider extends TileProvider {
  static final _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPng);
  }
}

class _FakeTransitRepository implements TransitRepository {
  @override
  Future<DataMeta?> getMeta() async => const DataMeta(
        dataVersion: 'test-1',
        boundingBox: BoundingBox(minLat: 0, maxLat: 1, minLng: 0, maxLng: 1),
        source: 'test',
        lastVerified: '2026-01-01',
        isSample: true,
      );

  @override
  Future<List<Place>> getPlaces() async => const [
        Place(
          id: 'p1',
          name: 'Test Place A',
          category: 'test',
          latitude: 0.48,
          longitude: 0.48,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
        Place(
          id: 'p2',
          name: 'Test Place B',
          category: null,
          latitude: 0.52,
          longitude: 0.52,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
      ];

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async => const [
        JeepneyRoute(
          id: 'r1',
          code: 'TEST-01',
          name: 'Test Route',
          origin: 'Test Place A',
          destination: 'Test Place B',
          notes: null,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
      ];

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async {
    final routes = await getJeepneyRoutes();
    return routes.where((r) => r.id == routeId).firstOrNull;
  }

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async => const [
        RouteStop(
          id: 's1',
          routeId: 'r1',
          stopOrder: 1,
          stopName: 'Stop 1',
          latitude: 0.48,
          longitude: 0.48,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
        RouteStop(
          id: 's2',
          routeId: 'r1',
          stopOrder: 2,
          stopName: 'Stop 2',
          latitude: 0.52,
          longitude: 0.52,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
      ];

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async => const [
        TricycleZone(
          id: 'z1',
          name: 'Test Zone',
          description: null,
          boundaryNotes: null,
          source: 'test',
          lastVerified: '2026-01-01',
          isSample: true,
        ),
      ];

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async => null;

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async => const [];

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
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async => const [];

  @override
  Future<DataStatusSummary> getDataStatusSummary() async =>
      const DataStatusSummary(
        dataVersion: 'test-1',
        tableCounts: {'places': 2},
        routesWithZeroStops: 0,
        placesLackingCoordinates: 0,
        oldestLastVerified: '2026-01-01',
        hasSampleData: true,
      );
}

class _MutableLocationService implements LocationService {
  LocationFetchResult result = const LocationFetchResult(
    status: LocationFetchStatus.ok,
    coordinate: LatLng(0.5, 0.5),
  );

  @override
  Future<LocationFetchResult> getCurrentLocation() async => result;

  @override
  Future<void> startNavigationUpdates(
    void Function(LocationFetchResult result) onUpdate,
  ) async {}

  @override
  Future<void> stopNavigationUpdates() async {}
}

class _ControllableRoadRouteService implements RoadRouteService {
  bool failRequests = false;
  final List<String> requestedProfiles = [];
  Completer<RoadRouteResult>? pendingCompleter;

  @override
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  }) async {
    requestedProfiles.add(profile);
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (failRequests) {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.offline,
        statusMessage: 'Routing service unreachable.',
      );
    }
    final midOffset = profile == 'foot-walking' ? -0.001 : 0.001;
    final km = HaversineDistanceService.computeHaversineKm(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    return RoadRouteResult(
      points: [
        origin,
        LatLng(
          (origin.latitude + destination.latitude) / 2 + midOffset,
          (origin.longitude + destination.longitude) / 2,
        ),
        destination,
      ],
      isRoadRouted: true,
      distanceKm: km,
      durationMinutes: (km / (profile == 'foot-walking' ? 5.0 : 18.0)) * 60.0,
    );
  }
}

Widget _buildTripTestApp({
  required _ControllableRoadRouteService roadService,
  required _MutableLocationService locationService,
  SavedTripStore? savedTripStore,
}) {
  return ProviderScope(
    overrides: [
      transitRepositoryProvider.overrideWithValue(_FakeTransitRepository()),
      mapTileProviderProvider.overrideWithValue(_TestMemoryTileProvider()),
      locationServiceProvider.overrideWithValue(locationService),
      roadRouteServiceProvider.overrideWithValue(roadService),
      savedTripStoreProvider.overrideWithValue(
        savedTripStore ?? InMemorySavedTripStore(),
      ),
    ],
    child: const SakaySaanApp(),
  );
}

ProviderContainer _mapContainer(WidgetTester tester) {
  final mapCtx = tester.element(find.byType(FlutterMap));
  return ProviderScope.containerOf(mapCtx);
}

Future<void> _addStopAtOffset(
  WidgetTester tester,
  Offset offset, {
  String modeLabel = 'Jeepney',
}) async {
  await tester.longPressAt(offset);
  await tester.pumpAndSettle();
  if (modeLabel != 'Jeepney') {
    await tester.tap(find.text(modeLabel));
    await tester.pumpAndSettle();
  }
  expect(find.text('Create stop'), findsOneWidget);
  expect(find.text('Navigate'), findsOneWidget);
  expect(find.text('Estimate'), findsNothing);
  await tester.tap(find.text('Create stop'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'stop selection, edit mode Save/Cancel, leg tap highlight & stop link, and pin-wins-over-line',
    (tester) async {
      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();

      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
        ),
      );
      await tester.pumpAndSettle();

      await _addStopAtOffset(tester, const Offset(300, 195), modeLabel: 'Jeepney');
      await _addStopAtOffset(tester, const Offset(480, 215), modeLabel: 'Tricycle');

      final container = _mapContainer(tester);
      final stops = container.read(exploreUiProvider).createdStops;
      expect(stops, hasLength(2));

      // Tap Stop 1 marker -> Stop details sheet opens with Edit & Delete, no Move stop
      await tester.tap(find.byKey(ValueKey('trip_stop_marker_${stops[0].id}')));
      await tester.pumpAndSettle();
      expect(find.text('Reached from Current Location', findRichText: true),
          findsNothing);
      expect(find.textContaining('Reached from Current Location'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Clear trip'), findsNothing);
      expect(find.text('Move stop'), findsNothing);

      // Edit -> Cancel keeps mode unchanged
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).createdStops[0].mode,
        ExploreOptionMode.jeepney,
      );

      // Edit -> Walk -> Save updates leg without moving stop location
      final oldCoord = stops[0].coordinate;
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final updatedStop1 = container.read(exploreUiProvider).createdStops[0];
      expect(updatedStop1.mode, ExploreOptionMode.walk);
      expect(updatedStop1.coordinate, oldCoord);

      // Walk leg uses a dotted polyline pattern while Tricycle uses solid
      final polylineLayer = tester.widget<PolylineLayer>(
        find.byType(PolylineLayer),
      );
      final dottedLines = polylineLayer.polylines
          .where((p) => p.pattern.spacingFactor != null)
          .toList();
      final solidLines = polylineLayer.polylines
          .where((p) => p.pattern == const StrokePattern.solid())
          .toList();
      expect(dottedLines, hasLength(1));
      expect(solidLines, hasLength(1));

      // Tap Leg 2 midpoint -> selects Leg 2, highlights it, dims Leg 1, NO Delete on leg
      final mapState = _mapContainer(tester);
      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final camera = mapWidget.mapController!.camera;
      final leg2Mid = mapState.read(exploreUiProvider).createdStops[1].routeCoordinates[1];
      final leg2MidScreen = camera.latLngToScreenPoint(leg2Mid);
      final mapTopLeft = tester.getTopLeft(find.byType(FlutterMap));
      await tester.tapAt(
        mapTopLeft + Offset(leg2MidScreen.x, leg2MidScreen.y),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(container.read(exploreUiProvider).selectionKind, TripSelectionKind.leg);
      expect(container.read(exploreUiProvider).selectedLegIndex, 1);
      expect(find.text('Select entire route'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);

      // Pin wins over line when tapping Stop 2 endpoint directly
      final stop2Screen = camera.latLngToScreenPoint(stops[1].coordinate);
      await tester.tapAt(mapTopLeft + Offset(stop2Screen.x, stop2Screen.y));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).selectionKind, TripSelectionKind.stop);
      expect(container.read(exploreUiProvider).selectedStopId, stops[1].id);

      // Re-select Leg 2 and tap Stop 1 name in Leg 2 sheet -> selects Stop 1
      await tester.tapAt(
        mapTopLeft + Offset(leg2MidScreen.x, leg2MidScreen.y),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text(updatedStop1.place.name).last);
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).selectionKind, TripSelectionKind.stop);
      expect(container.read(exploreUiProvider).selectedStopId, updatedStop1.id);

      // Tap empty map clears selection
      await tester.tapAt(const Offset(60, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).selectionKind, TripSelectionKind.none);
    },
  );

  testWidgets(
    'drag stop (unselected ignored, selected drags, drops on stop rejected, breaks jeepney -> Walk + Undo)',
    (tester) async {
      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();

      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
        ),
      );
      await tester.pumpAndSettle();

      // Create Stop 1 on TEST-01 Jeepney corridor & Stop 2
      final container = _mapContainer(tester);
      await container.read(exploreUiProvider.notifier).dropPinAndCalculateRoute(
            pinCoordinate: const LatLng(0.503, 0.503),
            boundingBox: const BoundingBox(minLat: 0, maxLat: 1, minLng: 0, maxLng: 1),
            knownPlaces: const [],
          );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create stop'));
      await tester.pumpAndSettle();

      await _addStopAtOffset(tester, const Offset(480, 260), modeLabel: 'Tricycle');

      final stop1 = container.read(exploreUiProvider).createdStops[0];
      final stop2 = container.read(exploreUiProvider).createdStops[1];
      final stop1InitialCoord = stop1.coordinate;

      // Hold-and-drag UNSELECTED stop -> does NOT move the stop
      final marker1Finder = find.byKey(ValueKey('trip_stop_marker_${stop1.id}'));
      final m1Center = tester.getCenter(marker1Finder);
      final gesture1 = await tester.startGesture(m1Center, kind: PointerDeviceKind.touch);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await gesture1.moveBy(const Offset(0, -80));
      await tester.pump();
      await gesture1.up();
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).createdStops[0].coordinate,
        stop1InitialCoord,
      );

      // Tap to SELECT Stop 1
      await tester.tap(marker1Finder);
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).selectedStopId, stop1.id);

      // Dropping selected Stop 1 onto Stop 2 rejects the move
      final m2Center = tester.getCenter(
        find.byKey(ValueKey('trip_stop_marker_${stop2.id}')),
      );
      final gestureReject = await tester.startGesture(
        tester.getCenter(marker1Finder),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(container.read(exploreUiProvider).isDraggingSelectedStop, isTrue);
      await gestureReject.moveTo(m2Center);
      await tester.pump();
      await gestureReject.up();
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).createdStops[0].coordinate,
        stop1InitialCoord,
      );
      expect(find.textContaining('Cannot drop a stop onto another stop'), findsOneWidget);

      // Hold-and-drag selected Stop 1 far off TEST-01 corridor (SE perpendicular) -> falls back to Walk
      final gestureDrag = await tester.startGesture(
        tester.getCenter(marker1Finder),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await gestureDrag.moveBy(const Offset(320, 260));
      await tester.pump();
      // Only the pinpoint detaches during drag; old leg polyline stays unmodified until release
      final dragUi = container.read(exploreUiProvider);
      expect(dragUi.dragPreviewCoordinate, isNot(stop1InitialCoord));
      expect(dragUi.displayPolylineForLeg(0).last, stop1InitialCoord);
      await gestureDrag.up();
      await tester.pumpAndSettle();

      final movedStop1 = container.read(exploreUiProvider).createdStops[0];
      expect(movedStop1.coordinate, isNot(stop1InitialCoord));
      expect(movedStop1.mode, ExploreOptionMode.walk);
      expect(find.textContaining('switched to Walk'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      // Tap Undo -> returns pin and old routes
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      final undoneStop1 = container.read(exploreUiProvider).createdStops[0];
      expect(undoneStop1.coordinate, stop1InitialCoord);
      expect(undoneStop1.mode, ExploreOptionMode.jeepney);
    },
  );

  testWidgets(
    'delete middle stop + Undo, Clear trip confirmation, offline failure keeps routes & pin, rapid edits latest wins',
    (tester) async {
      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();

      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
        ),
      );
      await tester.pumpAndSettle();

      await _addStopAtOffset(tester, const Offset(350, 260), modeLabel: 'Jeepney');
      await _addStopAtOffset(tester, const Offset(480, 320), modeLabel: 'Walk');

      final container = _mapContainer(tester);
      final stopsBefore = container.read(exploreUiProvider).createdStops;

      // Offline edit/delete keeps existing routes
      container.read(exploreUiProvider.notifier).setOfflineMode(true);
      await tester.tap(find.byKey(ValueKey('trip_stop_marker_${stopsBefore[0].id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(2));
      expect(find.textContaining('No internet connection'), findsOneWidget);

      // Back online: delete middle Stop 1 (no confirmation dialog) + Undo restores
      container.read(exploreUiProvider.notifier).setOfflineMode(false);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(1));
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(2));

      // Rapid edits: start Save on Leg 1 while switching selection to Stop 2 mid-flight
      final delayed = Completer<RoadRouteResult>();
      roadService.pendingCompleter = delayed;

      await tester.tap(find.byKey(ValueKey('trip_stop_marker_${stopsBefore[0].id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tricycle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();

      // Switch selection mid-calculation
      container.read(exploreUiProvider.notifier).selectStop(stopsBefore[1].id);
      await tester.pump();

      delayed.complete(
        RoadRouteResult(
          points: [
            const LatLng(0.5, 0.5),
            const LatLng(0.505, 0.505),
            stopsBefore[0].coordinate,
          ],
          isRoadRouted: true,
          distanceKm: 1.5,
          durationMinutes: 6.0,
        ),
      );
      roadService.pendingCompleter = null;
      await tester.pumpAndSettle();

      // Recalculation committed AND new selection preserved
      expect(
        container.read(exploreUiProvider).createdStops[0].mode,
        ExploreOptionMode.tricycle,
      );
      expect(container.read(exploreUiProvider).selectedStopId, stopsBefore[1].id);

      // Open Trip Summary -> Clear trip requires confirmation dialog
      await tester.tap(find.text('Trip (2 stops)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear trip'));
      await tester.pumpAndSettle();
      expect(find.text('Clear trip?'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, isEmpty);

      // Confirming a stop while road route is still in-flight still resolves & snaps it
      final slowRoute = Completer<RoadRouteResult>();
      roadService.pendingCompleter = slowRoute;
      await tester.longPressAt(const Offset(360, 220));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Create stop'));
      await tester.pump();
      expect(
        container.read(exploreUiProvider).createdStops.single.routeCoordinates,
        hasLength(2),
      );
      slowRoute.complete(
        RoadRouteResult(
          points: [
            const LatLng(0.5, 0.5),
            const LatLng(0.502, 0.502),
            container.read(exploreUiProvider).createdStops.single.coordinate,
          ],
          isRoadRouted: true,
          distanceKm: 1.2,
          durationMinutes: 4.0,
        ),
      );
      roadService.pendingCompleter = null;
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).createdStops.single.routeCoordinates,
        hasLength(3),
      );
    },
  );

  testWidgets(
    'select entire route, save (with duplicate Replace/Keep both) -> Bookmarks Routes reload, start/auto-advance/end navigation, tab switch & permission denied',
    (tester) async {
      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();
      final tripStore = InMemorySavedTripStore();

      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
          savedTripStore: tripStore,
        ),
      );
      await tester.pumpAndSettle();

      await _addStopAtOffset(tester, const Offset(350, 260), modeLabel: 'Jeepney');
      await _addStopAtOffset(tester, const Offset(480, 320), modeLabel: 'Walk');

      // Select entire route via Trip layer pill
      await tester.tap(find.text('Trip (2 stops)'));
      await tester.pumpAndSettle();
      expect(find.text('Trip Summary'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);

      // Save trip -> asks trip name
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Morning Commute');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();

      // Save duplicate name -> Replace or Keep both
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Morning Commute');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      expect(find.text('Trip name already exists'), findsOneWidget);
      await tester.tap(find.text('Keep both'));
      await tester.pumpAndSettle();

      expect((await tripStore.getAll()), hasLength(2));
      // Allow the trip-saved SnackBar timer to expire before tapping bottom sheet CTA
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Tap Navigate on Trip Summary -> opens Trip Preview -> Start Navigation
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Trip Preview'), findsOneWidget);
      expect(find.text('Start Navigation'), findsOneWidget);

      // Permission denied blocks Start Navigation with clear explanation
      final container = _mapContainer(tester);
      container.read(exploreUiProvider.notifier).setLocationPermissionGranted(false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isFalse);
      expect(
        find.textContaining('Location permission is required to start navigation'),
        findsOneWidget,
      );

      // Re-grant permission and Start Navigation
      container.read(exploreUiProvider.notifier).setLocationPermissionGranted(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isTrue);
      expect(find.byKey(const ValueKey('stop_navigation_top_button')), findsOneWidget);
      expect(find.text('Where do you want to go?'), findsNothing);
      expect(
        find.textContaining('Board at Your location • Alight at'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('nav_speed_badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_fare_badge')), findsOneWidget);

      // Next-in-line path renders in grey instead of disappearing
      final polyLayer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
      expect(
        polyLayer.polylines.any((p) => p.color == const Color(0xFF757575)),
        isTrue,
      );

      // Switch to Bookmarks tab mid-navigation & verify saved routes appear under Routes filter
      await tester.tap(find.text('Bookmarks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Routes'));
      await tester.pumpAndSettle();
      expect(find.text('Morning Commute'), findsOneWidget);
      expect(find.text('Morning Commute (2)'), findsOneWidget);

      // Return to Explore -> navigation state is preserved
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isTrue);
      expect(find.byKey(const ValueKey('stop_navigation_top_button')), findsOneWidget);

      // Off-route keeps current plan and does not silently reroute
      final legsBeforeOffRoute = container.read(exploreUiProvider).activeNavigation!.legs;
      container
          .read(exploreUiProvider.notifier)
          .updateNavigationLocation(const LatLng(0.65, 0.65));
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).activeNavigation!.legs.first.routeCoordinates,
        equals(legsBeforeOffRoute.first.routeCoordinates),
      );

      // Expand sheet to inspect per-stop ETAs and Done status
      await tester.tap(find.byKey(const ValueKey('nav_sheet_header_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav_stop_row_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_stop_row_1')), findsOneWidget);

      // Arrive at Stop 1 -> auto-advance to Leg 2 and mark Stop 1 as Done
      final stops = container.read(exploreUiProvider).createdStops;
      container
          .read(exploreUiProvider.notifier)
          .updateNavigationLocation(stops[0].coordinate);
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).activeNavigation!.currentLegIndex,
        1,
      );
      expect(find.text('Done'), findsOneWidget);

      // Arrive at Stop 2 -> summary sheet with total distance and total fare
      container
          .read(exploreUiProvider.notifier)
          .updateNavigationLocation(stops[1].coordinate);
      await tester.pumpAndSettle();
      expect(find.text('Destination reached'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_summary_distance')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_summary_fare')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('navigation_summary_done_btn')));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isFalse);
      // Search bar returns and all trip stops remain visible on the map
      expect(find.text('Where do you want to go?'), findsOneWidget);
      expect(
        find.byKey(ValueKey('trip_stop_marker_${stops[0].id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('trip_stop_marker_${stops[1].id}')),
        findsOneWidget,
      );

      // Clear trip, reload saved route from Bookmarks -> editable again!
      await tester.tap(find.text('Clear trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, isEmpty);

      await tester.tap(find.text('Bookmarks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Morning Commute').first);
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(2));
      expect(find.text('Trip Summary'), findsOneWidget);
    },
  );

  testWidgets(
    'full navigation checklist: single-pin Navigate without adding stop, walk-only no fare, Jeepney 14/2 regular vs 11.20/1.60 discounted setting, camera pan/recenter, GPS weak notice, early Stop navigation summary, and small screen non-overlap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();
      final tripStore = InMemorySavedTripStore();
      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
          savedTripStore: tripStore,
        ),
      );
      await tester.pumpAndSettle();

      final container = _mapContainer(tester);

      // 1. Tap existing "Navigate" button on a long-press pin with no stops:
      // creates route automatically, does NOT add pin to createdStops, and walk-only shows no fare badge.
      await tester.longPressAt(const Offset(220, 260));
      await tester.pumpAndSettle();
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Create stop'), findsOneWidget);
      // Switch mode to Walk before tapping Navigate -> shows preview first, then Start Navigation enters live mode
      await tester.tap(find.text('Walk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isFalse);
      expect(find.text('Start Navigation'), findsOneWidget);
      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();

      expect(container.read(exploreUiProvider).isNavigating, isTrue);
      expect(container.read(exploreUiProvider).createdStops, isEmpty);
      expect(
        container.read(exploreUiProvider).activeNavigation!.isSingleDestination,
        isTrue,
      );
      expect(
        container.read(exploreUiProvider).activeNavigation!.isWalkOnly,
        isTrue,
      );
      // Speed badge is shown, Fare badge is hidden on walk leg
      expect(find.byKey(const ValueKey('nav_speed_badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_fare_badge')), findsNothing);
      // Search bar is hidden while navigating
      expect(find.text('Where do you want to go?'), findsNothing);

      // Small screen non-overlap check: top Stop navigation button, bottom-left badges, and collapsed sheet do not overlap
      final stopBtnRect = tester.getRect(
        find.byKey(const ValueKey('stop_navigation_top_button')),
      );
      final speedBadgeRect = tester.getRect(
        find.byKey(const ValueKey('nav_speed_badge')),
      );
      final sheetRect = tester.getRect(
        find.byKey(const ValueKey('active_navigation_trip_sheet')),
      );
      expect(stopBtnRect.overlaps(speedBadgeRect), isFalse);
      expect(stopBtnRect.overlaps(sheetRect), isFalse);
      expect(speedBadgeRect.overlaps(sheetRect), isFalse);

      // Manual pan/zoom disengages camera follow and shows Recenter button on the right
      container
          .read(exploreUiProvider.notifier)
          .setNavigationCameraFollowing(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav_recenter_button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav_recenter_button')));
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).activeNavigation!.isCameraFollowing,
        isTrue,
      );
      expect(find.byKey(const ValueKey('nav_recenter_button')), findsNothing);

      // GPS weak/lost keeps last known position, shows short notice, does not end navigation
      final lastPos = container.read(exploreUiProvider).userCoordinate;
      container
          .read(exploreUiProvider.notifier)
          .markNavigationGpsWeakOrLost();
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isTrue);
      expect(container.read(exploreUiProvider).userCoordinate, equals(lastPos));
      expect(find.byKey(const ValueKey('gps_weak_notice_banner')), findsOneWidget);

      // Stop navigation from top button -> asks confirmation -> ends session -> walk-only summary shows distance only (no fare)
      await tester.tap(find.byKey(const ValueKey('stop_navigation_top_button')));
      await tester.pumpAndSettle();
      expect(find.text('Stop navigation?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('navigation_summary_sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_summary_distance')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_summary_fare')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('navigation_summary_done_btn')));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).isNavigating, isFalse);
      expect(find.text('Where do you want to go?'), findsOneWidget);
      // With no stops, GPS navigation line is removed and pin stays on map as unconfirmed pin
      expect(container.read(exploreUiProvider).routeCoordinates, isEmpty);
      expect(
        find.byKey(const ValueKey('unconfirmed_dropped_pin_marker')),
        findsOneWidget,
      );
      // Tapping the unconfirmed pin opens Create stop & Navigate sheet again
      await tester.tap(find.byKey(const ValueKey('unconfirmed_dropped_pin_marker')));
      await tester.pumpAndSettle();
      expect(find.text('Create stop'), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
      // Tapping empty map discards the unconfirmed pin
      await tester.tapAt(const Offset(50, 220));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('unconfirmed_dropped_pin_marker')),
        findsNothing,
      );

      // 2. Verify Jeepney fare calculation matrix (₱14.00 first 4 km + ₱2.00/km regular;
      //    ₱11.20 first 4 km + ₱1.60/km discounted via Settings -> PWD/Senior/Student Fare button)
      await tester.longPressAt(const Offset(240, 220));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeepney'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      expect(find.text('Start Navigation'), findsOneWidget);
      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nav_fare_badge')), findsOneWidget);
      // Base minimum fare for Jeepney (first 4 km) = ₱14.00
      expect(find.text('₱14.00'), findsOneWidget);

      // Open Settings -> Personal -> toggle PWD/Senior/Student Fare while navigating
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Personal'), findsOneWidget);
      await tester.tap(find.text('Personal'));
      await tester.pumpAndSettle();
      expect(find.text('PWD/Senior/Student Fare'), findsOneWidget);
      await tester.tap(find.text('PWD/Senior/Student Fare'));
      await tester.pumpAndSettle();
      expect(container.read(passengerTypeProvider), PassengerType.discounted);
      await tester.tapAt(const Offset(10, 10)); // close Personal modal sheet
      await tester.pumpAndSettle();

      // Return to Explore -> navigation state survived tab switch and fare updated to discounted ₱11.20
      await tester.tap(find.text('Explore').last);
      await tester.pumpAndSettle();
      container.read(exploreUiProvider.notifier).updateNavigationTelemetry(
            coordinate: container.read(exploreUiProvider).userCoordinate!,
            speedMps: 0.4, // below 1 km/h threshold -> shows 0 km/h
            compassHeadingDegrees: 45.0,
          );
      await tester.pumpAndSettle();
      expect(find.text('₱11.20'), findsOneWidget);

      // Clean up navigation & discard restored pin
      container.read(exploreUiProvider.notifier).stopNavigationEarly();
      await container.read(exploreUiProvider.notifier).dismissNavigationSummary();
      container.read(exploreUiProvider.notifier).closeOverlay();
      await tester.pumpAndSettle();
      expect(find.text('Where do you want to go?'), findsOneWidget);

      // 3. One-off pin navigation alongside existing trip stops:
      // Stop 1 exists, navigating to Pin 2 starts from GPS (not Stop 1), clears stop selection,
      // keeps Stop 1 secondary & unchanged, and after ending shows preview route from Stop 1 -> Pin 2.
      await _addStopAtOffset(tester, const Offset(150, 220), modeLabel: 'Walk');
      final stop1 = container.read(exploreUiProvider).createdStops.first;
      container.read(exploreUiProvider.notifier).selectStop(stop1.id);
      await tester.pumpAndSettle();
      expect(
        container.read(exploreUiProvider).selectionKind,
        TripSelectionKind.stop,
      );

      await tester.longPressAt(const Offset(260, 260));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeepney'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      // Clears stop selection and previews from Current Location (GPS), not Stop 1
      expect(
        container.read(exploreUiProvider).selectionKind,
        TripSelectionKind.none,
      );
      expect(find.text('Board at Current Location'), findsOneWidget);

      await tester.tap(find.text('Start Navigation'));
      await tester.pumpAndSettle();
      final navState = container.read(exploreUiProvider).activeNavigation!;
      expect(navState.originCoordinate, equals(const LatLng(0.5, 0.5)));
      expect(navState.isSingleDestination, isTrue);
      // Existing trip stops remain untouched and visible on map during pin nav
      expect(container.read(exploreUiProvider).createdStops, hasLength(1));
      expect(
        find.byKey(ValueKey('trip_stop_marker_${stop1.id}')),
        findsOneWidget,
      );

      // Stop and dismiss -> pin stays on map with preview route from Stop 1 -> Pin,
      // tapping pin allows Create stop to make it Stop 2.
      container.read(exploreUiProvider.notifier).stopNavigationEarly();
      await container.read(exploreUiProvider.notifier).dismissNavigationSummary();
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(1));
      expect(
        find.byKey(const ValueKey('unconfirmed_dropped_pin_marker')),
        findsOneWidget,
      );
      expect(
        container.read(exploreUiProvider).routeCoordinates.length,
        greaterThanOrEqualTo(2),
      );
      await tester.tap(find.byKey(const ValueKey('unconfirmed_dropped_pin_marker')));
      await tester.pumpAndSettle();
      expect(find.text('Create stop'), findsOneWidget);
      await tester.tap(find.text('Create stop'));
      await tester.pumpAndSettle();
      expect(container.read(exploreUiProvider).createdStops, hasLength(2));
    },
  );

  testWidgets(
    'collapsed Trip Summary pull-up bar opens and expands Trip Summary when dragged up',
    (tester) async {
      final roadService = _ControllableRoadRouteService();
      final locationService = _MutableLocationService();
      await tester.pumpWidget(
        _buildTripTestApp(
          roadService: roadService,
          locationService: locationService,
        ),
      );
      await tester.pumpAndSettle();

      await _addStopAtOffset(tester, const Offset(350, 260), modeLabel: 'Jeepney');
      await _addStopAtOffset(tester, const Offset(480, 320), modeLabel: 'Walk');

      // With a trip created and overlay closed, the collapsed Trip Summary pull-up bar is visible.
      final pullUpBar = find.byKey(const ValueKey('trip_summary_pull_up_bar'));
      expect(pullUpBar, findsOneWidget);

      // Dragging up opens the full Trip Summary sheet.
      await tester.drag(pullUpBar, const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip_summary_pull_up_bar')), findsNothing);
      expect(find.text('Trip Summary'), findsOneWidget);
      expect(find.byTooltip('Expand Trip Summary'), findsOneWidget);

      // Dragging up on Trip Summary expands it cleanly.
      await tester.drag(find.text('Trip Summary'), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse Trip Summary'), findsOneWidget);
    },
  );
}
