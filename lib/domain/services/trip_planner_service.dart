import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/data_models.dart';
import '../repositories/transit_repository.dart';
import 'distance_service.dart';
import 'fare_calculator.dart';

enum TripPreference {
  cheapest('cheapest'),
  fastest('fastest'),
  balanced('balanced');

  const TripPreference(this.value);

  final String value;

  static TripPreference tryParse(String? raw) {
    if (raw == null) return TripPreference.balanced;
    final normalized = raw.trim().toLowerCase();
    for (final value in TripPreference.values) {
      if (value.value == normalized) return value;
    }
    return TripPreference.balanced;
  }
}

enum PlannedLegMode {
  walk('walk', 'Walk'),
  jeepney('jeepney', 'Jeepney'),
  tricycle('tricycle', 'Tricycle');

  const PlannedLegMode(this.value, this.label);

  final String value;
  final String label;

  static PlannedLegMode tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    for (final mode in PlannedLegMode.values) {
      if (mode.value == normalized) return mode;
    }
    return PlannedLegMode.walk;
  }
}

class TripPlanRequest {
  const TripPlanRequest({
    required this.origin,
    required this.destination,
    this.originName = 'Origin',
    this.destinationName = 'Destination',
    this.preference = TripPreference.balanced,
    this.passengerType = PassengerType.regular,
    this.maxWalkingKm = 1.2,
    this.maxTransfers = 2,
    this.maxBudgetPhp,
    this.preferredModes = const <TransportMode>{},
    this.moneyVsSpeedRatio = 0.5,
  });

  final LatLng origin;
  final LatLng destination;
  final String originName;
  final String destinationName;
  final TripPreference preference;
  final PassengerType passengerType;
  final double maxWalkingKm;
  final int maxTransfers;
  final double? maxBudgetPhp;
  final Set<TransportMode> preferredModes;
  final double moneyVsSpeedRatio;
}

class TripPlanLeg {
  const TripPlanLeg({
    required this.mode,
    required this.fromName,
    required this.toName,
    required this.from,
    required this.to,
    required this.distanceKm,
    required this.durationMinutes,
    required this.fare,
    required this.isEstimate,
    required this.polyline,
    this.jeepneyRoute,
    this.tricycleZoneName,
    this.fareNote,
    this.source,
    this.lastVerified,
    this.isSample = false,
  });

  final PlannedLegMode mode;
  final String fromName;
  final String toName;
  final LatLng from;
  final LatLng to;
  final double distanceKm;
  final double durationMinutes;
  final double? fare;
  final bool isEstimate;
  final List<LatLng> polyline;
  final JeepneyRoute? jeepneyRoute;
  final String? tricycleZoneName;
  final String? fareNote;
  final String? source;
  final String? lastVerified;
  final bool isSample;

  Map<String, dynamic> toJson({bool includePolylines = true}) {
    return {
      'mode': mode.value,
      'mode_label': mode.label,
      'from_name': fromName,
      'to_name': toName,
      'from_lat': from.latitude,
      'from_lng': from.longitude,
      'to_lat': to.latitude,
      'to_lng': to.longitude,
      'distance_km': double.parse(distanceKm.toStringAsFixed(3)),
      'duration_minutes': double.parse(durationMinutes.toStringAsFixed(1)),
      'fare_php': fare != null ? double.parse(fare!.toStringAsFixed(2)) : null,
      'is_estimate': isEstimate,
      if (jeepneyRoute != null)
        'jeepney_route': {
          'id': jeepneyRoute!.id,
          'code': jeepneyRoute!.code,
          'name': jeepneyRoute!.name,
          'mode': jeepneyRoute!.mode.value,
          'boarding_basis': jeepneyRoute!.mode.isFlexibleCorridor
              ? 'flexible_corridor'
              : 'stop_based',
          'origin': jeepneyRoute!.origin,
          'destination': jeepneyRoute!.destination,
          'source': jeepneyRoute!.source,
          'last_verified': jeepneyRoute!.lastVerified,
          'is_sample': jeepneyRoute!.isSample,
        },
      if (tricycleZoneName != null) 'tricycle_zone_name': tricycleZoneName,
      if (fareNote != null) 'fare_note': fareNote,
      if (source != null) 'source': source,
      if (lastVerified != null) 'last_verified': lastVerified,
      'is_sample': isSample,
      if (includePolylines)
        'polyline': [
          for (final pt in polyline) [pt.latitude, pt.longitude],
        ],
    };
  }

  static TripPlanLeg fromJson(Map<String, dynamic> json) {
    final routeJson = json['jeepney_route'];
    final JeepneyRoute? route = routeJson is Map<String, dynamic>
        ? JeepneyRoute(
            id: routeJson['id']?.toString() ?? '',
            code: routeJson['code']?.toString() ?? '',
            name: routeJson['name']?.toString() ?? '',
            origin: routeJson['origin']?.toString() ?? '',
            destination: routeJson['destination']?.toString() ?? '',
            mode: TransportMode.tryParse(routeJson['mode']?.toString()) ??
                TransportMode.jeepney,
            notes: null,
            source: routeJson['source']?.toString() ?? 'Local route data',
            lastVerified: routeJson['last_verified']?.toString() ?? '2026-01-01',
            isSample: routeJson['is_sample'] == true,
          )
        : null;

    final rawPoly = json['polyline'];
    final polyline = <LatLng>[];
    if (rawPoly is List) {
      for (final point in rawPoly) {
        if (point is List && point.length >= 2 && point[0] is num && point[1] is num) {
          polyline.add(
            LatLng((point[0] as num).toDouble(), (point[1] as num).toDouble()),
          );
        }
      }
    }

    final from = LatLng(
      (json['from_lat'] as num).toDouble(),
      (json['from_lng'] as num).toDouble(),
    );
    final to = LatLng(
      (json['to_lat'] as num).toDouble(),
      (json['to_lng'] as num).toDouble(),
    );

    return TripPlanLeg(
      mode: PlannedLegMode.tryParse(json['mode']?.toString()),
      fromName: json['from_name']?.toString() ?? 'Origin',
      toName: json['to_name']?.toString() ?? 'Destination',
      from: from,
      to: to,
      distanceKm: (json['distance_km'] as num?)?.toDouble() ?? 0.0,
      durationMinutes: (json['duration_minutes'] as num?)?.toDouble() ?? 0.0,
      fare: (json['fare_php'] as num?)?.toDouble(),
      isEstimate: json['is_estimate'] == true,
      polyline: polyline.length >= 2 ? polyline : [from, to],
      jeepneyRoute: route,
      tricycleZoneName: json['tricycle_zone_name']?.toString(),
      fareNote: json['fare_note']?.toString(),
      source: json['source']?.toString(),
      lastVerified: json['last_verified']?.toString(),
      isSample: json['is_sample'] == true,
    );
  }
}

class TripPlanOption {
  const TripPlanOption({
    required this.optionId,
    required this.label,
    required this.originName,
    required this.origin,
    required this.destinationName,
    required this.destination,
    required this.legs,
    required this.totalFarePhp,
    required this.totalDistanceKm,
    required this.totalDurationMinutes,
    required this.walkingDistanceKm,
    required this.transfers,
    required this.fareIsEstimate,
    this.citations = const [],
  });

  final String optionId;
  final String label;
  final String originName;
  final LatLng origin;
  final String destinationName;
  final LatLng destination;
  final List<TripPlanLeg> legs;
  final double? totalFarePhp;
  final double totalDistanceKm;
  final double totalDurationMinutes;
  final double walkingDistanceKm;
  final int transfers;
  final bool fareIsEstimate;
  final List<String> citations;

  TripPlanOption copyWith({String? label}) {
    return TripPlanOption(
      optionId: optionId,
      label: label ?? this.label,
      originName: originName,
      origin: origin,
      destinationName: destinationName,
      destination: destination,
      legs: legs,
      totalFarePhp: totalFarePhp,
      totalDistanceKm: totalDistanceKm,
      totalDurationMinutes: totalDurationMinutes,
      walkingDistanceKm: walkingDistanceKm,
      transfers: transfers,
      fareIsEstimate: fareIsEstimate,
      citations: citations,
    );
  }

  Map<String, dynamic> toJson({bool includePolylines = true}) {
    return {
      'option_id': optionId,
      'label': label,
      'origin_name': originName,
      'origin_lat': origin.latitude,
      'origin_lng': origin.longitude,
      'destination_name': destinationName,
      'destination_lat': destination.latitude,
      'destination_lng': destination.longitude,
      'total_fare_php': totalFarePhp != null
          ? double.parse(totalFarePhp!.toStringAsFixed(2))
          : null,
      'total_distance_km': double.parse(totalDistanceKm.toStringAsFixed(3)),
      'total_duration_minutes': double.parse(
        totalDurationMinutes.toStringAsFixed(1),
      ),
      'walking_distance_km': double.parse(
        walkingDistanceKm.toStringAsFixed(3),
      ),
      'transfers': transfers,
      'fare_is_estimate': fareIsEstimate,
      'legs': [
        for (final leg in legs) leg.toJson(includePolylines: includePolylines),
      ],
      'citations': citations,
    };
  }

  static TripPlanOption fromJson(Map<String, dynamic> json) {
    final rawLegs = json['legs'];
    final legs = <TripPlanLeg>[
      if (rawLegs is List)
        for (final item in rawLegs)
          if (item is Map<String, dynamic>) TripPlanLeg.fromJson(item),
    ];

    final origin = LatLng(
      (json['origin_lat'] as num?)?.toDouble() ??
          (legs.isNotEmpty ? legs.first.from.latitude : 0.0),
      (json['origin_lng'] as num?)?.toDouble() ??
          (legs.isNotEmpty ? legs.first.from.longitude : 0.0),
    );
    final destination = LatLng(
      (json['destination_lat'] as num?)?.toDouble() ??
          (legs.isNotEmpty ? legs.last.to.latitude : 0.0),
      (json['destination_lng'] as num?)?.toDouble() ??
          (legs.isNotEmpty ? legs.last.to.longitude : 0.0),
    );

    return TripPlanOption(
      optionId: json['option_id']?.toString() ?? 'option_custom',
      label: json['label']?.toString() ?? 'balanced',
      originName: json['origin_name']?.toString() ?? 'Origin',
      origin: origin,
      destinationName: json['destination_name']?.toString() ?? 'Destination',
      destination: destination,
      legs: legs,
      totalFarePhp: (json['total_fare_php'] as num?)?.toDouble(),
      totalDistanceKm:
          (json['total_distance_km'] as num?)?.toDouble() ??
          legs.fold<double>(0.0, (sum, l) => sum + l.distanceKm),
      totalDurationMinutes:
          (json['total_duration_minutes'] as num?)?.toDouble() ??
          legs.fold<double>(0.0, (sum, l) => sum + l.durationMinutes),
      walkingDistanceKm:
          (json['walking_distance_km'] as num?)?.toDouble() ??
          legs
              .where((l) => l.mode == PlannedLegMode.walk)
              .fold<double>(0.0, (sum, l) => sum + l.distanceKm),
      transfers: (json['transfers'] as num?)?.toInt() ?? 0,
      fareIsEstimate: json['fare_is_estimate'] == true,
      citations: [
        if (json['citations'] is List)
          for (final c in (json['citations'] as List)) c.toString(),
      ],
    );
  }
}

class TripPlanResult {
  const TripPlanResult({
    required this.options,
    this.failureReason,
    this.suggestedRelaxation,
    this.citations = const [],
  });

  final List<TripPlanOption> options;
  final String? failureReason;
  final String? suggestedRelaxation;
  final List<String> citations;

  bool get hasOptions => options.isNotEmpty;

  Map<String, dynamic> toJson({bool includePolylines = true}) {
    return {
      'options': [
        for (final opt in options) opt.toJson(includePolylines: includePolylines),
      ],
      'failure_reason': failureReason,
      'suggested_relaxation': suggestedRelaxation,
      'citations': citations,
    };
  }
}

abstract interface class RouteGeometryStore {
  Future<List<LatLng>> getRoutePolyline(String routeId);
}

abstract interface class MultiSegmentRouteGeometryStore {
  Future<List<List<LatLng>>> getRouteSegments(String routeId);
}

extension RouteGeometrySegmentsX on RouteGeometryStore {
  Future<List<List<LatLng>>> getRouteSegments(String routeId) async {
    if (this is MultiSegmentRouteGeometryStore) {
      return (this as MultiSegmentRouteGeometryStore).getRouteSegments(routeId);
    }
    final poly = await getRoutePolyline(routeId);
    return poly.length >= 2 ? [poly] : const [];
  }
}

abstract interface class TripPlannerService {
  Future<TripPlanResult> planTrip(TripPlanRequest request);
}

/// Grounded trip planner built over SakaySaan's existing transit repository,
/// GPX highway geometries, road routing service, and fare calculator.
/// Never invents routes or fares.
class DefaultTripPlannerService implements TripPlannerService {
  const DefaultTripPlannerService({
    required this.repository,
    required this.roadRouteService,
    required this.fareCalculator,
    this.routeGeometryStore,
  });

  final TransitRepository repository;
  final RoadRouteService roadRouteService;
  final FareCalculator fareCalculator;
  final RouteGeometryStore? routeGeometryStore;

  static const double _walkSpeedKmh = 5.0;
  static const double _jeepneySpeedKmh = 18.0;
  static const double _tricycleSpeedKmh = 15.0;
  static const double _transferWaitMinutes = 4.0;
  static const double _zoneMatchRadiusKm = 2.0;

  @override
  Future<TripPlanResult> planTrip(TripPlanRequest request) async {
    // Spatial pre-filter: query only transit routes whose bounding boxes
    // overlap both the origin corridor and the destination corridor instead of
    // brute-forcing all routes across the country.
    final paddingDeg = ((request.maxWalkingKm + 1.5) / 100.0).clamp(0.035, 0.25);
    final originBox = BoundingBox(
      minLat: request.origin.latitude - paddingDeg,
      maxLat: request.origin.latitude + paddingDeg,
      minLng: request.origin.longitude - paddingDeg,
      maxLng: request.origin.longitude + paddingDeg,
    );
    final destBox = BoundingBox(
      minLat: request.destination.latitude - paddingDeg,
      maxLat: request.destination.latitude + paddingDeg,
      minLng: request.destination.longitude - paddingDeg,
      maxLng: request.destination.longitude + paddingDeg,
    );
    final originRoutes = await repository.queryRoutes(bounds: originBox);
    final jeepneyRoutes = originRoutes
        .where((r) => !r.hasBounds || r.intersectsBounds(destBox))
        .toList(growable: false);
    final tricycleZones = await repository.getTricycleZones();
    final modeFareRules = <TransportMode, FareRule?>{
      TransportMode.jeepney: await repository.getActiveFareRule(
        TransportMode.jeepney,
      ),
      TransportMode.tricycle: await repository.getActiveFareRule(
        TransportMode.tricycle,
      ),
    };
    final modeTimeRules = <TransportMode, TravelTimeRule?>{
      TransportMode.jeepney: await repository.getTravelTimeRule(
        TransportMode.jeepney,
      ),
      TransportMode.tricycle: await repository.getTravelTimeRule(
        TransportMode.tricycle,
      ),
    };
    final jeepneyFareRule = modeFareRules[TransportMode.jeepney];
    final tricycleFareRule = modeFareRules[TransportMode.tricycle];
    final tricycleTimeRule = modeTimeRules[TransportMode.tricycle];

    final candidates = <TripPlanOption>[];
    var optSeq = 0;

    // 1. Walk-only candidate (always added with Haversine; snapped via ORS only if selected).
    final directWalkKm = HaversineDistanceService.computeHaversineKm(
      request.origin.latitude,
      request.origin.longitude,
      request.destination.latitude,
      request.destination.longitude,
    );
    final walkMins = _minutesFromDistance(directWalkKm, _walkSpeedKmh);
    candidates.add(
      TripPlanOption(
        optionId: 'opt_${++optSeq}',
        label: 'balanced',
        originName: request.originName,
        origin: request.origin,
        destinationName: request.destinationName,
        destination: request.destination,
        legs: [
          TripPlanLeg(
            mode: PlannedLegMode.walk,
            fromName: request.originName,
            toName: request.destinationName,
            from: request.origin,
            to: request.destination,
            distanceKm: directWalkKm,
            durationMinutes: walkMins,
            fare: 0.0,
            isEstimate: false,
            polyline: [request.origin, request.destination],
            source: 'Haversine fallback',
          ),
        ],
        totalFarePhp: 0.0,
        totalDistanceKm: directWalkKm,
        totalDurationMinutes: walkMins,
        walkingDistanceKm: directWalkKm,
        transfers: 0,
        fareIsEstimate: false,
        citations: const ['Walk estimate'],
      ),
    );

    // Preload zone places to support tricycle legs strictly inside zones.
    final zonePlaceMap = <String, List<Place>>{};
    for (final zone in tricycleZones) {
      final zonePlaces = await repository.getPlacesForTricycleZone(zone.id);
      if (zonePlaces.any((p) => p.hasCoordinates)) {
        zonePlaceMap[zone.id] = zonePlaces;
      }
    }

    // 2. Direct Tricycle candidate when both ends lie in a matched zone area.
    for (final zone in tricycleZones) {
      final places = zonePlaceMap[zone.id];
      if (places == null) continue;
      final nearOrigin = _nearestPlaceWithin(
        request.origin,
        places,
        _zoneMatchRadiusKm,
      );
      final nearDest = _nearestPlaceWithin(
        request.destination,
        places,
        _zoneMatchRadiusKm,
      );
      if (nearOrigin == null || nearDest == null) continue;

      final trikeKm = directWalkKm;
      final estimate = _estimateLegFare(
        originName: request.originName,
        origin: request.origin,
        destName: request.destinationName,
        dest: request.destination,
        mode: TransportMode.tricycle,
        passengerType: request.passengerType,
        distanceKm: trikeKm,
        activeFareRule: tricycleFareRule,
        travelTimeRule: tricycleTimeRule,
        originIsSample: zone.isSample,
      );
      final trikeMins =
          estimate.travelTimeMinutes ??
          _minutesFromDistance(trikeKm, _tricycleSpeedKmh);
      candidates.add(
        TripPlanOption(
          optionId: 'opt_${++optSeq}',
          label: 'balanced',
          originName: request.originName,
          origin: request.origin,
          destinationName: request.destinationName,
          destination: request.destination,
          legs: [
            TripPlanLeg(
              mode: PlannedLegMode.tricycle,
              fromName: request.originName,
              toName: request.destinationName,
              from: request.origin,
              to: request.destination,
              distanceKm: trikeKm,
              durationMinutes: trikeMins,
              fare: estimate.fare,
              isEstimate: true,
              polyline: [request.origin, request.destination],
              tricycleZoneName: zone.name,
              fareNote: estimate.fareMessage ?? estimate.discountNote,
              source: zone.source,
              lastVerified: zone.lastVerified,
              isSample: zone.isSample,
            ),
          ],
          totalFarePhp: estimate.fare,
          totalDistanceKm: trikeKm,
          totalDurationMinutes: trikeMins,
          walkingDistanceKm: 0.0,
          transfers: 0,
          fareIsEstimate: true,
          citations: [
            'Tricycle zone: ${zone.name}',
            if (estimate.fareSource != null)
              '${estimate.fareSource} (${estimate.fareLastVerified ?? ''})'.trim(),
          ],
        ),
      );
    }

    // 3. Evaluate single-route transit options (with Walk or Tricycle feeders).
    final originZones = [
      for (final zone in tricycleZones)
        if (zonePlaceMap[zone.id] != null &&
            _nearestPlaceWithin(
                  request.origin,
                  zonePlaceMap[zone.id]!,
                  _zoneMatchRadiusKm,
                ) !=
                null)
          zone,
    ];
    final destZones = [
      for (final zone in tricycleZones)
        if (zonePlaceMap[zone.id] != null &&
            _nearestPlaceWithin(
                  request.destination,
                  zonePlaceMap[zone.id]!,
                  _zoneMatchRadiusKm,
                ) !=
                null)
          zone,
    ];
    final accessLimitKm = originZones.isNotEmpty
        ? math.max(request.maxWalkingKm, 4.0)
        : request.maxWalkingKm;
    final egressLimitKm = destZones.isNotEmpty
        ? math.max(request.maxWalkingKm, 4.0)
        : request.maxWalkingKm;

    final routeCache = <String, _LoadedRoute>{};
    Future<_LoadedRoute> loadRoute(
      JeepneyRoute route, {
      List<RouteStop>? preloadedStops,
    }) async {
      final cached = routeCache[route.id];
      if (cached != null) return cached;
      final rawStops =
          preloadedStops ?? await repository.getRouteStops(route.id);
      final stops = rawStops.where((s) => s.hasCoordinates).toList();
      final isP2p =
          route.name.toLowerCase().contains('p2p') ||
          route.code.toLowerCase().contains('p2p');
      final isStopBased = route.mode.isStopBased || isP2p;
      final gpxSegments =
          await routeGeometryStore?.getRouteSegments(route.id) ?? const [];
      final fareRule = modeFareRules.containsKey(route.mode)
          ? modeFareRules[route.mode]
          : (modeFareRules[route.mode] =
                await repository.getActiveFareRule(route.mode));
      final timeRule = modeTimeRules.containsKey(route.mode)
          ? modeTimeRules[route.mode]
          : (modeTimeRules[route.mode] =
                await repository.getTravelTimeRule(route.mode));
      final loaded = _LoadedRoute(
        route: route,
        stops: stops,
        gpxSegments: gpxSegments,
        isStopBased: isStopBased,
        fareRule: fareRule,
        timeRule: timeRule,
      );
      routeCache[route.id] = loaded;
      return loaded;
    }

    Future<void> preloadRoutes(Iterable<JeepneyRoute> routes) async {
      final missing = <JeepneyRoute>[
        for (final r in routes)
          if (!routeCache.containsKey(r.id)) r,
      ];
      if (missing.isEmpty) return;
      final stopsByRoute = await repository.getRouteStopsBatch(
        missing.map((r) => r.id),
      );
      for (final r in missing) {
        await loadRoute(r, preloadedStops: stopsByRoute[r.id] ?? const []);
      }
    }

    await preloadRoutes(jeepneyRoutes);

    for (final route in jeepneyRoutes) {
      final loaded = await loadRoute(route);
      final matchedSegments = <({
        LatLng boardCoord,
        LatLng alightCoord,
        String boardName,
        String alightName,
        double boardWalkKm,
        double alightWalkKm,
        List<LatLng> slicedTrack,
        bool hasRealTrackGeometry,
        bool isReverse,
      })>[];

      if (loaded.isStopBased) {
        final stopMatch = _bestStopBasedMatch(
          origin: request.origin,
          destination: request.destination,
          stops: loaded.stops,
          gpxSegments: loaded.gpxSegments,
          maxWalkingKm: request.maxWalkingKm,
          accessLimitKm: accessLimitKm,
          egressLimitKm: egressLimitKm,
        );
        if (stopMatch != null) {
          matchedSegments.add((
            boardCoord: stopMatch.boardCoord,
            alightCoord: stopMatch.alightCoord,
            boardName: stopMatch.boardName,
            alightName: stopMatch.alightName,
            boardWalkKm: stopMatch.boardWalkKm,
            alightWalkKm: stopMatch.alightWalkKm,
            slicedTrack: stopMatch.slicedTrack,
            hasRealTrackGeometry: stopMatch.hasRealTrackGeometry,
            isReverse: false,
          ));
        }
      } else {
        final baseSegments = loaded.gpxSegments.isNotEmpty
            ? loaded.gpxSegments
            : [
                if (loaded.stops.length >= 2)
                  [
                    for (final s in loaded.stops)
                      LatLng(s.latitude!, s.longitude!),
                  ],
              ];
        if (baseSegments.isEmpty) continue;

        final hasRealHighwayGeometry = loaded.gpxSegments.isNotEmpty;
        for (final seg in baseSegments) {
          if (seg.length < 2) continue;
          final match = _bestHighwayPassByMatch(
            origin: request.origin,
            destination: request.destination,
            roadPoints: seg,
            stops: loaded.stops,
            routeName: route.name,
          );
          if (match == null) continue;
          if (match.boardWalkKm > accessLimitKm ||
              match.alightWalkKm > egressLimitKm) {
            continue;
          }
          matchedSegments.add((
            boardCoord: match.boardCoord,
            alightCoord: match.alightCoord,
            boardName: match.boardName,
            alightName: match.alightName,
            boardWalkKm: match.boardWalkKm,
            alightWalkKm: match.alightWalkKm,
            slicedTrack: _sliceRoadPolyline(
              roadPoints: seg,
              boardSegmentIdx: match.boardSegmentIdx,
              boardCoord: match.boardCoord,
              alightSegmentIdx: match.alightSegmentIdx,
              alightCoord: match.alightCoord,
            ),
            hasRealTrackGeometry: hasRealHighwayGeometry,
            isReverse: false,
          ));
        }
      }

      for (final match in matchedSegments) {
        final builtRide = await _buildRideLeg(
          loaded: loaded,
          boardCoord: match.boardCoord,
          alightCoord: match.alightCoord,
          boardName: match.boardName,
          alightName: match.alightName,
          slicedTrack: match.slicedTrack,
          hasRealTrackGeometry: match.hasRealTrackGeometry,
          isReverse: match.isReverse,
          passengerType: request.passengerType,
          fallbackFareRule: jeepneyFareRule,
        );
        await _emitAccessEgressVariants(
          request: request,
          candidates: candidates,
          nextOptionId: () => 'opt_${++optSeq}',
          coreLegs: [builtRide.leg],
          coreCitations: [
            builtRide.routeCitation,
            builtRide.boardingCitation,
            if (builtRide.estimate.fareSource != null)
              builtRide.estimate.fareSource!,
          ],
          firstBoardCoord: match.boardCoord,
          firstBoardName: match.boardName,
          firstBoardWalkKm: match.boardWalkKm,
          lastAlightCoord: match.alightCoord,
          lastAlightName: match.alightName,
          lastAlightWalkKm: match.alightWalkKm,
          originZones: originZones,
          destZones: destZones,
          tricycleFareRule: tricycleFareRule,
          tricycleTimeRule: tricycleTimeRule,
        );
      }
    }

    // 4. Multi-route stitching (Route A -> transfer -> Route B) so trips don't
    // force marathon walks when two local routes or a tricycle transfer connect.
    if (request.maxTransfers >= 1) {
      final destRoutes = await repository.queryRoutes(bounds: destBox);
      await preloadRoutes([...originRoutes, ...destRoutes]);
      await _appendStitchedTwoRouteCandidates(
        request: request,
        originRoutes: [for (final r in originRoutes) routeCache[r.id]!],
        destRoutes: [for (final r in destRoutes) routeCache[r.id]!],
        originZones: originZones,
        destZones: destZones,
        tricycleZones: tricycleZones,
        zonePlaceMap: zonePlaceMap,
        accessLimitKm: accessLimitKm,
        egressLimitKm: egressLimitKm,
        modeFareRules: modeFareRules,
        modeTimeRules: modeTimeRules,
        fallbackFareRule: jeepneyFareRule,
        tricycleFareRule: tricycleFareRule,
        tricycleTimeRule: tricycleTimeRule,
        candidates: candidates,
        nextOptionId: () => 'opt_${++optSeq}',
      );
    }

    // Apply hard constraints (walking limit, transfer limit, optional budget).
    var transitWalkRejected = 0;
    double? minTransitWalkKm;
    double? minShortWalkOnlyKm;
    var transferRejected = 0;
    var budgetRejected = 0;
    final feasible = <TripPlanOption>[];

    for (final opt in candidates) {
      if (opt.walkingDistanceKm > request.maxWalkingKm) {
        final hasTransitLeg = opt.legs.any(
          (l) => l.mode != PlannedLegMode.walk,
        );
        if (hasTransitLeg) {
          transitWalkRejected++;
          if (minTransitWalkKm == null ||
              opt.walkingDistanceKm < minTransitWalkKm) {
            minTransitWalkKm = opt.walkingDistanceKm;
          }
        } else if (opt.walkingDistanceKm <= 8.0) {
          if (minShortWalkOnlyKm == null ||
              opt.walkingDistanceKm < minShortWalkOnlyKm) {
            minShortWalkOnlyKm = opt.walkingDistanceKm;
          }
        }
        continue;
      }
      if (opt.transfers > request.maxTransfers) {
        transferRejected++;
        continue;
      }
      if (request.maxBudgetPhp != null &&
          opt.totalFarePhp != null &&
          opt.totalFarePhp! > request.maxBudgetPhp!) {
        budgetRejected++;
        continue;
      }
      feasible.add(opt);
    }

    if (feasible.isEmpty) {
      String reason =
          'No connecting transit route found between ${request.originName} and ${request.destinationName} within current constraints.';
      String relaxation =
          'Try selecting points closer to a jeepney route or tricycle zone, or increase your Walking Threshold in Settings.';
      if (transitWalkRejected > 0 &&
          transferRejected == 0 &&
          budgetRejected == 0 &&
          minTransitWalkKm != null) {
        reason =
            'Found transit options require at least ${minTransitWalkKm.toStringAsFixed(2)} km of walking, exceeding your ${request.maxWalkingKm.toStringAsFixed(2)} km limit.';
        relaxation =
            'Increase your Walking Threshold in Settings (try ${(minTransitWalkKm + 0.2).toStringAsFixed(1)} km).';
      } else if (minShortWalkOnlyKm != null &&
          transferRejected == 0 &&
          budgetRejected == 0) {
        reason =
            'No transit route found; direct walking is ${minShortWalkOnlyKm.toStringAsFixed(2)} km, exceeding your ${request.maxWalkingKm.toStringAsFixed(2)} km limit.';
        relaxation =
            'Increase your Walking Threshold in Settings to allow walking or reach a nearby stop.';
      } else if (budgetRejected > 0) {
        reason =
            'All found options exceed the maximum budget of PHP ${request.maxBudgetPhp!.toStringAsFixed(2)}.';
        relaxation = 'Increase the maximum budget or allow walking further.';
      } else if (transferRejected > 0) {
        reason =
            'All found options exceed the maximum transfer limit (${request.maxTransfers}).';
        relaxation = 'Increase allowed transfers.';
      }
      return TripPlanResult(
        options: const [],
        failureReason: reason,
        suggestedRelaxation: relaxation,
      );
    }

    final pareto = _pruneDominatedOptions(
      feasible,
      preferredModes: request.preferredModes,
    );
    final labeled = _assignLabelsAndSort(
      pareto,
      request.preference,
      preferredModes: request.preferredModes,
      moneyVsSpeedRatio: request.moneyVsSpeedRatio,
      maxWalkingKm: request.maxWalkingKm,
    );
    final topOptions = labeled.length > 5 ? labeled.sublist(0, 5) : labeled;
    final hydratedTop = await _hydrateTopOptions(
      topOptions,
      passengerType: request.passengerType,
      modeFareRules: modeFareRules,
      modeTimeRules: modeTimeRules,
      fallbackFareRule: jeepneyFareRule,
    );
    final allCitations = <String>{
      for (final opt in hydratedTop) ...opt.citations,
    }.toList();

    return TripPlanResult(
      options: hydratedTop,
      citations: allCitations,
    );
  }

  Future<List<TripPlanOption>> _hydrateTopOptions(
    List<TripPlanOption> options, {
    required PassengerType passengerType,
    required Map<TransportMode, FareRule?> modeFareRules,
    required Map<TransportMode, TravelTimeRule?> modeTimeRules,
    required FareRule? fallbackFareRule,
  }) async {
    if (options.isEmpty) return options;
    final pending = <String, Future<RoadRouteResult>>{};
    String keyFor(String profile, LatLng from, LatLng to) =>
        '$profile:${from.latitude.toStringAsFixed(4)},${from.longitude.toStringAsFixed(4)}'
        '->${to.latitude.toStringAsFixed(4)},${to.longitude.toStringAsFixed(4)}';

    for (final opt in options) {
      for (final leg in opt.legs) {
        String? profile;
        if (leg.mode == PlannedLegMode.walk &&
            leg.distanceKm > 0.02 &&
            leg.polyline.length <= 2) {
          profile = 'foot-walking';
        } else if (leg.mode == PlannedLegMode.tricycle &&
            leg.polyline.length <= 2) {
          profile = 'driving-car';
        } else if (leg.mode == PlannedLegMode.jeepney &&
            leg.jeepneyRoute != null &&
            leg.isEstimate &&
            leg.polyline.length <= 2 &&
            _usesRoadNetwork(leg.jeepneyRoute!.mode)) {
          profile = 'driving-car';
        }
        if (profile != null) {
          final k = keyFor(profile, leg.from, leg.to);
          pending.putIfAbsent(
            k,
            () => roadRouteService.getRoadRoute(
              origin: leg.from,
              destination: leg.to,
              profile: profile!,
            ),
          );
        }
      }
    }
    if (pending.isEmpty) return options;

    final keys = pending.keys.toList(growable: false);
    final results = await Future.wait(pending.values);
    final resolved = <String, RoadRouteResult>{
      for (var i = 0; i < keys.length; i++) keys[i]: results[i],
    };

    return [
      for (final opt in options)
        (() {
          final updatedLegs = <TripPlanLeg>[];
          var changed = false;
          for (final leg in opt.legs) {
            final profile = leg.mode == PlannedLegMode.walk
                ? 'foot-walking'
                : 'driving-car';
            final r = resolved[keyFor(profile, leg.from, leg.to)];
            if (r == null || (!r.isRoadRouted && r.points.length <= 2)) {
              updatedLegs.add(leg);
              continue;
            }
            changed = true;
            final pts = r.points.length >= 2 ? r.points : leg.polyline;
            final distKm = r.distanceKm ?? leg.distanceKm;
            if (leg.mode == PlannedLegMode.walk) {
              updatedLegs.add(
                TripPlanLeg(
                  mode: leg.mode,
                  fromName: leg.fromName,
                  toName: leg.toName,
                  from: leg.from,
                  to: leg.to,
                  distanceKm: distKm,
                  durationMinutes:
                      r.durationMinutes ??
                      _minutesFromDistance(distKm, _walkSpeedKmh),
                  fare: 0.0,
                  isEstimate: !r.isRoadRouted,
                  polyline: pts,
                  source: r.isRoadRouted ? 'OpenRouteService' : leg.source,
                ),
              );
            } else {
              final mode = leg.jeepneyRoute?.mode ??
                  (leg.mode == PlannedLegMode.tricycle
                      ? TransportMode.tricycle
                      : TransportMode.jeepney);
              final est = _estimateLegFare(
                originName: leg.fromName,
                origin: leg.from,
                destName: leg.toName,
                dest: leg.to,
                mode: mode,
                passengerType: passengerType,
                distanceKm: distKm,
                activeFareRule: modeFareRules[mode] ?? fallbackFareRule,
                travelTimeRule: modeTimeRules[mode],
                originIsSample: leg.isSample,
              );
              updatedLegs.add(
                TripPlanLeg(
                  mode: leg.mode,
                  fromName: leg.fromName,
                  toName: leg.toName,
                  from: leg.from,
                  to: leg.to,
                  distanceKm: distKm,
                  durationMinutes:
                      est.travelTimeMinutes ??
                      r.durationMinutes ??
                      leg.durationMinutes,
                  fare: est.fare ?? leg.fare,
                  isEstimate: leg.mode == PlannedLegMode.tricycle ||
                      !r.isRoadRouted ||
                      est.pricingSource == FarePricingSource.fareRule,
                  polyline: pts,
                  jeepneyRoute: leg.jeepneyRoute,
                  tricycleZoneName: leg.tricycleZoneName,
                  fareNote: est.fareMessage ?? est.discountNote ?? leg.fareNote,
                  source: leg.source,
                  lastVerified: leg.lastVerified,
                  isSample: leg.isSample,
                ),
              );
            }
          }
          if (!changed) return opt;
          return _assembleOption(
            optionId: opt.optionId,
            originName: opt.originName,
            origin: opt.origin,
            destinationName: opt.destinationName,
            destination: opt.destination,
            legs: updatedLegs,
            citations: opt.citations,
          ).copyWith(label: opt.label);
        })(),
    ];
  }

  TripPlanOption _assembleOption({
    required String optionId,
    required String originName,
    required LatLng origin,
    required String destinationName,
    required LatLng destination,
    required List<TripPlanLeg> legs,
    required List<String> citations,
  }) {
    final totalDist = legs.fold<double>(0.0, (sum, l) => sum + l.distanceKm);
    final walkDist = legs
        .where((l) => l.mode == PlannedLegMode.walk)
        .fold<double>(0.0, (sum, l) => sum + l.distanceKm);
    final rideCount = legs.where((l) => l.mode != PlannedLegMode.walk).length;
    final transfers = math.max(0, rideCount - 1);
    final totalTime =
        legs.fold<double>(0.0, (sum, l) => sum + l.durationMinutes) +
        (transfers * _transferWaitMinutes);

    final rideLegs = legs.where((l) => l.mode != PlannedLegMode.walk).toList();
    double? totalFare = 0.0;
    for (final leg in rideLegs) {
      if (leg.fare == null) {
        totalFare = null;
        break;
      }
      totalFare = totalFare! + leg.fare!;
    }

    return TripPlanOption(
      optionId: optionId,
      label: 'balanced',
      originName: originName,
      origin: origin,
      destinationName: destinationName,
      destination: destination,
      legs: legs,
      totalFarePhp: totalFare,
      totalDistanceKm: totalDist,
      totalDurationMinutes: totalTime,
      walkingDistanceKm: walkDist,
      transfers: transfers,
      fareIsEstimate: legs.any((l) => l.isEstimate),
      citations: citations,
    );
  }

  FareEstimateResult _estimateLegFare({
    required String originName,
    required LatLng origin,
    required String destName,
    required LatLng dest,
    required TransportMode mode,
    required PassengerType passengerType,
    required double distanceKm,
    required FareRule? activeFareRule,
    required TravelTimeRule? travelTimeRule,
    required bool originIsSample,
  }) {
    final originPlace = Place(
      id: 'plan_origin',
      name: originName,
      category: null,
      latitude: origin.latitude,
      longitude: origin.longitude,
      source: 'planner',
      lastVerified: '2026-01-01',
      isSample: originIsSample,
    );
    final destPlace = Place(
      id: 'plan_dest',
      name: destName,
      category: null,
      latitude: dest.latitude,
      longitude: dest.longitude,
      source: 'planner',
      lastVerified: '2026-01-01',
      isSample: originIsSample,
    );
    return fareCalculator.estimate(
      origin: originPlace,
      destination: destPlace,
      mode: mode,
      passengerType: passengerType,
      distanceResult: DistanceResult(
        distanceKm: distanceKm,
        label: 'estimated',
        isStraightLineEstimate: false,
      ),
      matchingFixedFare: null,
      activeFareRule: activeFareRule,
      travelTimeRule: travelTimeRule,
    );
  }

  static bool _usesRoadNetwork(TransportMode mode) {
    return switch (mode) {
      TransportMode.jeepney ||
      TransportMode.bus ||
      TransportMode.shareTaxi ||
      TransportMode.van ||
      TransportMode.tricycle => true,
      TransportMode.ferry ||
      TransportMode.motorboat ||
      TransportMode.lightRail ||
      TransportMode.subway ||
      TransportMode.railway ||
      TransportMode.train => false,
    };
  }

  /// Matches stop-based vehicles strictly to defined `stops` (stations, terminals,
  /// ports, or authorized points), never arbitrary points along the polyline.
  /// When GPX track segments exist, slices the real path only between the matched stops.
  static ({
    LatLng boardCoord,
    LatLng alightCoord,
    String boardName,
    String alightName,
    double boardWalkKm,
    double alightWalkKm,
    List<LatLng> slicedTrack,
    bool hasRealTrackGeometry,
  })? _bestStopBasedMatch({
    required LatLng origin,
    required LatLng destination,
    required List<RouteStop> stops,
    required List<List<LatLng>> gpxSegments,
    required double maxWalkingKm,
    double? accessLimitKm,
    double? egressLimitKm,
  }) {
    if (stops.length < 2) return null;

    final maxAccess = accessLimitKm ?? maxWalkingKm;
    final maxEgress = egressLimitKm ?? maxWalkingKm;
    var bestWalkSum = double.infinity;
    var bestRideKm = double.infinity;
    int? bestBoardIdx;
    int? bestAlightIdx;
    var bestBoardWalkKm = 0.0;
    var bestAlightWalkKm = 0.0;

    for (var i = 0; i < stops.length; i++) {
      final b = stops[i];
      if (!b.hasCoordinates) continue;
      final boardWalkKm = HaversineDistanceService.computeHaversineKm(
        origin.latitude,
        origin.longitude,
        b.latitude!,
        b.longitude!,
      );
      if (boardWalkKm > maxAccess) continue;

      for (var j = i + 1; j < stops.length; j++) {
        final a = stops[j];
        if (!a.hasCoordinates) continue;
        final alightWalkKm = HaversineDistanceService.computeHaversineKm(
          a.latitude!,
          a.longitude!,
          destination.latitude,
          destination.longitude,
        );
        if (alightWalkKm > maxEgress) continue;
        if (accessLimitKm == null &&
            egressLimitKm == null &&
            boardWalkKm + alightWalkKm > maxWalkingKm) {
          continue;
        }

        final rideKm = HaversineDistanceService.computeHaversineKm(
          b.latitude!,
          b.longitude!,
          a.latitude!,
          a.longitude!,
        );
        if (rideKm < 0.05) continue;

        final walkSum = boardWalkKm + alightWalkKm;
        if (walkSum < bestWalkSum - 1e-4 ||
            ((walkSum - bestWalkSum).abs() <= 1e-4 && rideKm < bestRideKm)) {
          bestWalkSum = walkSum;
          bestRideKm = rideKm;
          bestBoardIdx = i;
          bestAlightIdx = j;
          bestBoardWalkKm = boardWalkKm;
          bestAlightWalkKm = alightWalkKm;
        }
      }
    }

    if (bestBoardIdx == null || bestAlightIdx == null) return null;

    final boardStop = stops[bestBoardIdx];
    final alightStop = stops[bestAlightIdx];
    final boardCoord = LatLng(boardStop.latitude!, boardStop.longitude!);
    final alightCoord = LatLng(alightStop.latitude!, alightStop.longitude!);

    List<LatLng>? realSlice;
    for (final seg in gpxSegments) {
      if (seg.length < 2) continue;
      final bHits = _projectTargetOntoRoad(boardCoord, seg)
        ..sort((x, y) => x.distanceKm.compareTo(y.distanceKm));
      final aHits = _projectTargetOntoRoad(alightCoord, seg)
        ..sort((x, y) => x.distanceKm.compareTo(y.distanceKm));
      if (bHits.isEmpty || aHits.isEmpty) continue;
      final bBest = bHits.first;
      final aBest = aHits.first;
      if (bBest.distanceKm <= 0.5 &&
          aBest.distanceKm <= 0.5 &&
          bBest.progress < aBest.progress - 1e-4) {
        realSlice = _sliceRoadPolyline(
          roadPoints: seg,
          boardSegmentIdx: bBest.segmentIdx,
          boardCoord: boardCoord,
          alightSegmentIdx: aBest.segmentIdx,
          alightCoord: alightCoord,
        );
        break;
      }
    }

    final stopFallback = <LatLng>[
      for (var k = bestBoardIdx; k <= bestAlightIdx; k++)
        if (stops[k].hasCoordinates) LatLng(stops[k].latitude!, stops[k].longitude!),
    ];

    return (
      boardCoord: boardCoord,
      alightCoord: alightCoord,
      boardName: boardStop.stopName,
      alightName: alightStop.stopName,
      boardWalkKm: bestBoardWalkKm,
      alightWalkKm: bestAlightWalkKm,
      slicedTrack: realSlice ?? stopFallback,
      hasRealTrackGeometry: realSlice != null,
    );
  }

  static ({
    LatLng boardCoord,
    LatLng alightCoord,
    String boardName,
    String alightName,
    double boardWalkKm,
    double alightWalkKm,
    int boardSegmentIdx,
    int alightSegmentIdx,
  })? _bestHighwayPassByMatch({
    required LatLng origin,
    required LatLng destination,
    required List<LatLng> roadPoints,
    required List<RouteStop> stops,
    required String routeName,
  }) {
    if (roadPoints.length < 2) return null;

    final originHits = _projectTargetOntoRoad(origin, roadPoints);
    final destHits = _projectTargetOntoRoad(destination, roadPoints);

    // Keep top closest candidate segments (plus global best) so matching stays O(k^2) fast
    // even on 300-point GPX highways while still handling routes that loop past an area twice.
    originHits.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    destHits.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    final topOrigin = originHits.take(12).toList();
    final topDest = destHits.take(12).toList();

    double bestScore = double.infinity;
    ({
      LatLng boardCoord,
      LatLng alightCoord,
      String boardName,
      String alightName,
      double boardWalkKm,
      double alightWalkKm,
      int boardSegmentIdx,
      int alightSegmentIdx,
    })? best;

    for (final b in topOrigin) {
      for (final a in topDest) {
        if (b.progress >= a.progress - 1e-4) continue;
        final rideDist = HaversineDistanceService.computeHaversineKm(
          b.coord.latitude,
          b.coord.longitude,
          a.coord.latitude,
          a.coord.longitude,
        );
        if (rideDist < 0.05) continue;
        final walkSum = b.distanceKm + a.distanceKm;
        if (walkSum < bestScore) {
          bestScore = walkSum;
          best = (
            boardCoord: b.coord,
            alightCoord: a.coord,
            boardName: _roadsideLabel(
              b.coord,
              stops: stops,
              routeName: routeName,
              isBoarding: true,
            ),
            alightName: _roadsideLabel(
              a.coord,
              stops: stops,
              routeName: routeName,
              isBoarding: false,
            ),
            boardWalkKm: b.distanceKm,
            alightWalkKm: a.distanceKm,
            boardSegmentIdx: b.segmentIdx,
            alightSegmentIdx: a.segmentIdx,
          );
        }
      }
    }
    return best;
  }

  static List<({
    int segmentIdx,
    double progress,
    LatLng coord,
    double distanceKm,
  })> _projectTargetOntoRoad(LatLng target, List<LatLng> roadPoints) {
    final hits = <({
      int segmentIdx,
      double progress,
      LatLng coord,
      double distanceKm,
    })>[];

    const latScale = 111.0;
    final lngScale = 111.0 * math.cos(target.latitude * math.pi / 180.0);

    for (var i = 0; i < roadPoints.length - 1; i++) {
      final a = roadPoints[i];
      final b = roadPoints[i + 1];

      final vx = (b.longitude - a.longitude) * lngScale;
      final vy = (b.latitude - a.latitude) * latScale;
      final wx = (target.longitude - a.longitude) * lngScale;
      final wy = (target.latitude - a.latitude) * latScale;

      final lenSq = vx * vx + vy * vy;
      final t = lenSq > 1e-10
          ? ((wx * vx + wy * vy) / lenSq).clamp(0.0, 1.0)
          : 0.0;
      final projLat = a.latitude + (b.latitude - a.latitude) * t;
      final projLng = a.longitude + (b.longitude - a.longitude) * t;
      final distKm = HaversineDistanceService.computeHaversineKm(
        target.latitude,
        target.longitude,
        projLat,
        projLng,
      );

      hits.add((
        segmentIdx: i,
        progress: i + t,
        coord: LatLng(projLat, projLng),
        distanceKm: distKm,
      ));
    }
    return hits;
  }

  static String _roadsideLabel(
    LatLng coord, {
    required List<RouteStop> stops,
    required String routeName,
    required bool isBoarding,
  }) {
    RouteStop? nearest;
    var bestKm = double.infinity;
    for (final s in stops) {
      if (!s.hasCoordinates) continue;
      final d = HaversineDistanceService.computeHaversineKm(
        coord.latitude,
        coord.longitude,
        s.latitude!,
        s.longitude!,
      );
      if (d < bestKm) {
        bestKm = d;
        nearest = s;
      }
    }
    if (nearest != null && bestKm <= 0.12) {
      return isBoarding
          ? 'Highway at ${nearest.stopName}'
          : nearest.stopName;
    }
    if (nearest != null && bestKm <= 0.5) {
      return isBoarding
          ? 'Roadside highway near ${nearest.stopName}'
          : 'Highway near ${nearest.stopName}';
    }
    return isBoarding
        ? 'Roadside highway ($routeName)'
        : 'Drop-off along $routeName';
  }

  static List<LatLng> _sliceRoadPolyline({
    required List<LatLng> roadPoints,
    required int boardSegmentIdx,
    required LatLng boardCoord,
    required int alightSegmentIdx,
    required LatLng alightCoord,
  }) {
    final pts = <LatLng>[boardCoord];
    for (var i = boardSegmentIdx + 1; i <= alightSegmentIdx; i++) {
      if (i >= 0 && i < roadPoints.length) {
        pts.add(roadPoints[i]);
      }
    }
    pts.add(alightCoord);
    return pts;
  }

  static Place? _nearestPlaceWithin(
    LatLng point,
    List<Place> places,
    double maxKm,
  ) {
    Place? best;
    var bestKm = double.infinity;
    for (final p in places) {
      if (!p.hasCoordinates) continue;
      final km = HaversineDistanceService.computeHaversineKm(
        point.latitude,
        point.longitude,
        p.latitude!,
        p.longitude!,
      );
      if (km <= maxKm && km < bestKm) {
        bestKm = km;
        best = p;
      }
    }
    return best;
  }

  static List<TripPlanOption> _pruneDominatedOptions(
    List<TripPlanOption> options, {
    Set<TransportMode> preferredModes = const <TransportMode>{},
  }) {
    final kept = <TripPlanOption>[];
    for (final candidate in options) {
      final candPreferred =
          preferredModes.isNotEmpty &&
          _matchesPreferredModes(candidate, preferredModes);
      var dominated = false;
      for (final other in options) {
        if (identical(candidate, other)) continue;
        // Never allow a non-preferred mode to prune out an option in the
        // user's preferred transport modes.
        if (candPreferred && !_matchesPreferredModes(other, preferredModes)) {
          continue;
        }
        final otherFare = other.totalFarePhp ?? double.infinity;
        final candFare = candidate.totalFarePhp ?? double.infinity;
        final noWorse =
            otherFare <= candFare + 0.01 &&
            other.totalDurationMinutes <= candidate.totalDurationMinutes + 0.1 &&
            other.transfers <= candidate.transfers &&
            other.walkingDistanceKm <= candidate.walkingDistanceKm + 0.01;
        final strictlyBetter =
            otherFare < candFare - 0.01 ||
            other.totalDurationMinutes < candidate.totalDurationMinutes - 0.1 ||
            other.transfers < candidate.transfers ||
            other.walkingDistanceKm < candidate.walkingDistanceKm - 0.01;
        if (noWorse && strictlyBetter) {
          dominated = true;
          break;
        }
      }
      if (!dominated) {
        kept.add(candidate);
      }
    }
    return kept.isEmpty ? options : kept;
  }

  static bool _matchesPreferredModes(
    TripPlanOption option,
    Set<TransportMode> preferredModes,
  ) {
    if (preferredModes.isEmpty) return true;
    final rideLegs = option.legs.where((l) => l.mode != PlannedLegMode.walk);
    if (rideLegs.isEmpty) return false;
    for (final leg in rideLegs) {
      final mode = leg.jeepneyRoute?.mode ??
          (leg.mode == PlannedLegMode.tricycle
              ? TransportMode.tricycle
              : TransportMode.jeepney);
      if (!preferredModes.contains(mode)) return false;
    }
    return true;
  }

  static List<TripPlanOption> _assignLabelsAndSort(
    List<TripPlanOption> options,
    TripPreference preference, {
    Set<TransportMode> preferredModes = const <TransportMode>{},
    double moneyVsSpeedRatio = 0.5,
    double maxWalkingKm = 1.2,
  }) {
    if (options.isEmpty) return options;
    final ratio = moneyVsSpeedRatio.clamp(0.0, 1.0).toDouble();
    final fareWeight = (1.0 - ratio) * 1.6;
    final timeWeight = 0.3 + ratio * 1.5;
    final softWalkCap = math.min(maxWalkingKm, 1.2);
    double weightedScore(TripPlanOption o) {
      final prefBonus =
          preferredModes.isNotEmpty && _matchesPreferredModes(o, preferredModes)
          ? -40.0
          : 0.0;
      final longWalkPenalty = o.walkingDistanceKm > softWalkCap
          ? (o.walkingDistanceKm - softWalkCap) * 35.0
          : 0.0;
      return ((o.totalFarePhp ?? 25.0) * fareWeight) +
          (o.totalDurationMinutes * timeWeight) +
          (o.transfers * 5.0) +
          (o.walkingDistanceKm * 6.0) +
          longWalkPenalty +
          prefBonus;
    }

    final cheapestIdx = _bestIndexBy(
      options,
      (o) => o.totalFarePhp ?? double.infinity,
    );
    final fastestIdx = _bestIndexBy(options, (o) => o.totalDurationMinutes);
    final balancedIdx = _bestIndexBy(options, weightedScore);

    final labeled = <TripPlanOption>[
      for (var i = 0; i < options.length; i++)
        options[i].copyWith(
          label: i == cheapestIdx && i == fastestIdx
              ? 'cheapest'
              : (i == cheapestIdx
                    ? 'cheapest'
                    : (i == fastestIdx
                          ? 'fastest'
                          : (i == balancedIdx ? 'balanced' : 'balanced'))),
        ),
    ];

    labeled.sort((a, b) {
      if (preferredModes.isNotEmpty) {
        final prefA = _matchesPreferredModes(a, preferredModes);
        final prefB = _matchesPreferredModes(b, preferredModes);
        if (prefA != prefB) return prefA ? -1 : 1;
      }
      return switch (preference) {
        TripPreference.cheapest => (() {
          final fareA = a.totalFarePhp ?? double.infinity;
          final fareB = b.totalFarePhp ?? double.infinity;
          final fareCmp = fareA.compareTo(fareB);
          if (fareCmp != 0) return fareCmp;
          final walkCmp = a.walkingDistanceKm.compareTo(b.walkingDistanceKm);
          if ((a.walkingDistanceKm - b.walkingDistanceKm).abs() > 0.05) {
            return walkCmp;
          }
          return a.totalDurationMinutes.compareTo(b.totalDurationMinutes);
        })(),
        TripPreference.fastest => (() {
          final timeCmp = a.totalDurationMinutes.compareTo(
            b.totalDurationMinutes,
          );
          if ((a.totalDurationMinutes - b.totalDurationMinutes).abs() > 0.5) {
            return timeCmp;
          }
          return a.walkingDistanceKm.compareTo(b.walkingDistanceKm);
        })(),
        TripPreference.balanced => weightedScore(a).compareTo(weightedScore(b)),
      };
    });
    return labeled;
  }

  static int _bestIndexBy(
    List<TripPlanOption> options,
    double Function(TripPlanOption) metric,
  ) {
    var bestIdx = 0;
    var bestVal = metric(options.first);
    for (var i = 1; i < options.length; i++) {
      final val = metric(options[i]);
      if (val < bestVal) {
        bestVal = val;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  static double _polylineDistanceKm(
    List<LatLng> points, {
    required LatLng fallbackStart,
    required LatLng fallbackEnd,
  }) {
    if (points.length >= 2) {
      var sum = 0.0;
      for (var i = 0; i < points.length - 1; i++) {
        sum += HaversineDistanceService.computeHaversineKm(
          points[i].latitude,
          points[i].longitude,
          points[i + 1].latitude,
          points[i + 1].longitude,
        );
      }
      return sum;
    }
    return HaversineDistanceService.computeHaversineKm(
      fallbackStart.latitude,
      fallbackStart.longitude,
      fallbackEnd.latitude,
      fallbackEnd.longitude,
    );
  }

  static double _minutesFromDistance(double km, double speedKmh) {
    if (speedKmh <= 0) return 0;
    final mins = (km / speedKmh) * 60.0;
    return km > 0.01 && mins < 1.0 ? 1.0 : mins;
  }

  Future<TripPlanLeg?> _buildWalkLeg({
    required String fromName,
    required String toName,
    required LatLng from,
    required LatLng to,
    required double straightKm,
    bool snapToRoad = false,
  }) async {
    if (straightKm <= 0.02) return null;
    RoadRouteResult? roadRoute;
    if (snapToRoad) {
      roadRoute = await roadRouteService.getRoadRoute(
        origin: from,
        destination: to,
        profile: 'foot-walking',
      );
    }
    final distKm = roadRoute?.distanceKm ?? straightKm;
    final mins =
        roadRoute?.durationMinutes ??
        _minutesFromDistance(distKm, _walkSpeedKmh);
    final pts =
        roadRoute != null && roadRoute.points.length >= 2 ? roadRoute.points : [from, to];
    return TripPlanLeg(
      mode: PlannedLegMode.walk,
      fromName: fromName,
      toName: toName,
      from: from,
      to: to,
      distanceKm: distKm,
      durationMinutes: mins,
      fare: 0.0,
      isEstimate: false,
      polyline: pts,
    );
  }

  TripPlanLeg _buildTricycleFeederLeg({
    required String fromName,
    required String toName,
    required LatLng from,
    required LatLng to,
    required double distanceKm,
    required TricycleZone zone,
    required PassengerType passengerType,
    required FareRule? tricycleFareRule,
    required TravelTimeRule? tricycleTimeRule,
  }) {
    final estimate = _estimateLegFare(
      originName: fromName,
      origin: from,
      destName: toName,
      dest: to,
      mode: TransportMode.tricycle,
      passengerType: passengerType,
      distanceKm: distanceKm,
      activeFareRule: tricycleFareRule,
      travelTimeRule: tricycleTimeRule,
      originIsSample: zone.isSample,
    );
    final mins =
        estimate.travelTimeMinutes ??
        _minutesFromDistance(distanceKm, _tricycleSpeedKmh);
    return TripPlanLeg(
      mode: PlannedLegMode.tricycle,
      fromName: fromName,
      toName: toName,
      from: from,
      to: to,
      distanceKm: distanceKm,
      durationMinutes: mins,
      fare: estimate.fare,
      isEstimate: true,
      polyline: [from, to],
      tricycleZoneName: zone.name,
      fareNote: estimate.fareMessage ?? estimate.discountNote,
      source: zone.source,
      lastVerified: zone.lastVerified,
      isSample: zone.isSample,
    );
  }

  Future<({
    TripPlanLeg leg,
    String routeCitation,
    String boardingCitation,
    FareEstimateResult estimate,
  })> _buildRideLeg({
    required _LoadedRoute loaded,
    required LatLng boardCoord,
    required LatLng alightCoord,
    required String boardName,
    required String alightName,
    required List<LatLng> slicedTrack,
    required bool hasRealTrackGeometry,
    required bool isReverse,
    required PassengerType passengerType,
    required FareRule? fallbackFareRule,
    bool snapToRoad = false,
  }) async {
    final route = loaded.route;
    var ridePolyline = slicedTrack;
    var rideKm = _polylineDistanceKm(
      slicedTrack,
      fallbackStart: boardCoord,
      fallbackEnd: alightCoord,
    );
    double? roadDurationMins;
    var isRoadSnapped = hasRealTrackGeometry;

    if (snapToRoad && !hasRealTrackGeometry && _usesRoadNetwork(route.mode)) {
      final rideResult = await roadRouteService.getRoadRoute(
        origin: boardCoord,
        destination: alightCoord,
        profile: 'driving-car',
      );
      if (rideResult.isRoadRouted && rideResult.points.length >= 2) {
        ridePolyline = rideResult.points;
        isRoadSnapped = true;
      }
      if (rideResult.distanceKm != null) {
        rideKm = rideResult.distanceKm!;
      }
      roadDurationMins = rideResult.durationMinutes;
    }

    final estimate = _estimateLegFare(
      originName: boardName,
      origin: boardCoord,
      destName: alightName,
      dest: alightCoord,
      mode: route.mode,
      passengerType: passengerType,
      distanceKm: rideKm,
      activeFareRule: loaded.fareRule ?? fallbackFareRule,
      travelTimeRule: loaded.timeRule,
      originIsSample: route.isSample,
    );
    final rideMins =
        estimate.travelTimeMinutes ??
        roadDurationMins ??
        _minutesFromDistance(rideKm, _jeepneySpeedKmh);

    final effectiveRoute = isReverse
        ? JeepneyRoute(
            id: route.id,
            code: route.code,
            name: '${route.name} (Inbound)',
            origin: route.destination,
            destination: route.origin,
            mode: route.mode,
            notes: route.notes,
            source: route.source,
            lastVerified: route.lastVerified,
            isSample: route.isSample,
          )
        : route;

    final leg = TripPlanLeg(
      mode: PlannedLegMode.jeepney,
      fromName: boardName,
      toName: alightName,
      from: boardCoord,
      to: alightCoord,
      distanceKm: rideKm,
      durationMinutes: rideMins,
      fare: estimate.fare,
      isEstimate:
          !isRoadSnapped ||
          estimate.pricingSource == FarePricingSource.fareRule,
      polyline: ridePolyline,
      jeepneyRoute: effectiveRoute,
      fareNote: estimate.fareMessage ?? estimate.discountNote,
      source: route.source,
      lastVerified: route.lastVerified,
      isSample: route.isSample,
    );
    final routeCitation = loaded.isStopBased
        ? '${route.mode.label} route ${effectiveRoute.code}: ${effectiveRoute.name}'
        : 'Jeepney route ${effectiveRoute.code}: ${effectiveRoute.name}';
    final boardingCitation = loaded.isStopBased
        ? 'Stop boarding: $boardName -> $alightName'
        : 'Highway boarding: $boardName -> $alightName';
    return (
      leg: leg,
      routeCitation: routeCitation,
      boardingCitation: boardingCitation,
      estimate: estimate,
    );
  }

  Future<void> _emitAccessEgressVariants({
    required TripPlanRequest request,
    required List<TripPlanOption> candidates,
    required String Function() nextOptionId,
    required List<TripPlanLeg> coreLegs,
    required List<String> coreCitations,
    required LatLng firstBoardCoord,
    required String firstBoardName,
    required double firstBoardWalkKm,
    required LatLng lastAlightCoord,
    required String lastAlightName,
    required double lastAlightWalkKm,
    required List<TricycleZone> originZones,
    required List<TricycleZone> destZones,
    required FareRule? tricycleFareRule,
    required TravelTimeRule? tricycleTimeRule,
  }) async {
    final accessWalkLeg = firstBoardWalkKm <= request.maxWalkingKm
        ? await _buildWalkLeg(
            fromName: request.originName,
            toName: firstBoardName,
            from: request.origin,
            to: firstBoardCoord,
            straightKm: firstBoardWalkKm,
          )
        : null;
    final actualBoardWalkKm = accessWalkLeg?.distanceKm ?? firstBoardWalkKm;

    final egressWalkLeg = lastAlightWalkKm <= request.maxWalkingKm
        ? await _buildWalkLeg(
            fromName: lastAlightName,
            toName: request.destinationName,
            from: lastAlightCoord,
            to: request.destination,
            straightKm: lastAlightWalkKm,
          )
        : null;
    final actualAlightWalkKm = egressWalkLeg?.distanceKm ?? lastAlightWalkKm;

    final accessOptions = <({List<TripPlanLeg> legs, List<String> citations})>[
      if (firstBoardWalkKm <= request.maxWalkingKm &&
          actualBoardWalkKm <= request.maxWalkingKm)
        (
          legs: [?accessWalkLeg],
          citations: const <String>[],
        ),
      if (firstBoardWalkKm > 0.25)
        for (final zone in originZones)
          (
            legs: [
              _buildTricycleFeederLeg(
                fromName: request.originName,
                toName: firstBoardName,
                from: request.origin,
                to: firstBoardCoord,
                distanceKm: actualBoardWalkKm,
                zone: zone,
                passengerType: request.passengerType,
                tricycleFareRule: tricycleFareRule,
                tricycleTimeRule: tricycleTimeRule,
              ),
            ],
            citations: ['Tricycle zone: ${zone.name}'],
          ),
    ];

    final egressOptions = <({List<TripPlanLeg> legs, List<String> citations})>[
      if (lastAlightWalkKm <= request.maxWalkingKm &&
          actualAlightWalkKm <= request.maxWalkingKm)
        (
          legs: [?egressWalkLeg],
          citations: const <String>[],
        ),
      if (lastAlightWalkKm > 0.25)
        for (final zone in destZones)
          (
            legs: [
              _buildTricycleFeederLeg(
                fromName: lastAlightName,
                toName: request.destinationName,
                from: lastAlightCoord,
                to: request.destination,
                distanceKm: actualAlightWalkKm,
                zone: zone,
                passengerType: request.passengerType,
                tricycleFareRule: tricycleFareRule,
                tricycleTimeRule: tricycleTimeRule,
              ),
            ],
            citations: ['Tricycle zone: ${zone.name}'],
          ),
    ];

    for (final acc in accessOptions) {
      for (final egr in egressOptions) {
        candidates.add(
          _assembleOption(
            optionId: nextOptionId(),
            originName: request.originName,
            origin: request.origin,
            destinationName: request.destinationName,
            destination: request.destination,
            legs: [...acc.legs, ...coreLegs, ...egr.legs],
            citations: {
              ...acc.citations,
              ...coreCitations,
              ...egr.citations,
            }.toList(),
          ),
        );
      }
    }
  }

  Future<void> _appendStitchedTwoRouteCandidates({
    required TripPlanRequest request,
    required List<_LoadedRoute> originRoutes,
    required List<_LoadedRoute> destRoutes,
    required List<TricycleZone> originZones,
    required List<TricycleZone> destZones,
    required List<TricycleZone> tricycleZones,
    required Map<String, List<Place>> zonePlaceMap,
    required double accessLimitKm,
    required double egressLimitKm,
    required Map<TransportMode, FareRule?> modeFareRules,
    required Map<TransportMode, TravelTimeRule?> modeTimeRules,
    required FareRule? fallbackFareRule,
    required FareRule? tricycleFareRule,
    required TravelTimeRule? tricycleTimeRule,
    required List<TripPlanOption> candidates,
    required String Function() nextOptionId,
  }) async {
    if (originRoutes.isEmpty || destRoutes.isEmpty) return;
    final directKm = HaversineDistanceService.computeHaversineKm(
      request.origin.latitude,
      request.origin.longitude,
      request.destination.latitude,
      request.destination.longitude,
    );
    final maxTransferWalkKm = math.min(request.maxWalkingKm, 0.8);
    final originAnchors = <String, List<_RouteBoardChain>>{};
    final destAnchors = <String, List<_RouteAlightChain>>{};

    for (final rA in originRoutes) {
      final chains = _buildOriginChains(rA, request.origin, accessLimitKm);
      if (chains.isNotEmpty) originAnchors[rA.route.id] = chains;
    }
    for (final rB in destRoutes) {
      final chains = _buildDestChains(rB, request.destination, egressLimitKm);
      if (chains.isNotEmpty) destAnchors[rB.route.id] = chains;
    }

    final bridgeCandidatePool = <String, _LoadedRoute>{
      for (final r in originRoutes) r.route.id: r,
      for (final r in destRoutes) r.route.id: r,
    };

    Future<List<_BridgeMatch>> findRouteBridgeMatches(
      LatLng from,
      LatLng to,
    ) async {
      final fromBox = BoundingBox(
        minLat: from.latitude - 0.015,
        maxLat: from.latitude + 0.015,
        minLng: from.longitude - 0.015,
        maxLng: from.longitude + 0.015,
      );
      final toBox = BoundingBox(
        minLat: to.latitude - 0.015,
        maxLat: to.latitude + 0.015,
        minLng: to.longitude - 0.015,
        maxLng: to.longitude + 0.015,
      );
      final midRoutes = (await repository.queryRoutes(bounds: fromBox))
          .where((r) => !r.hasBounds || r.intersectsBounds(toBox))
          .toList(growable: false);
      final missingBridgeIds = [
        for (final r in midRoutes)
          if (!bridgeCandidatePool.containsKey(r.id)) r.id,
      ];
      final batchBridgeStops = missingBridgeIds.isEmpty
          ? const <String, List<RouteStop>>{}
          : await repository.getRouteStopsBatch(missingBridgeIds);
      final matches = <_BridgeMatch>[];
      for (final route in midRoutes) {
        var loaded = bridgeCandidatePool[route.id];
        if (loaded == null) {
          final rawStops = batchBridgeStops[route.id] ?? const <RouteStop>[];
          final stops = rawStops.where((s) => s.hasCoordinates).toList();
          final isP2p =
              route.name.toLowerCase().contains('p2p') ||
              route.code.toLowerCase().contains('p2p');
          final gpxSegments =
              await routeGeometryStore?.getRouteSegments(route.id) ?? const [];
          final fareRule = modeFareRules.containsKey(route.mode)
              ? modeFareRules[route.mode]
              : (modeFareRules[route.mode] =
                    await repository.getActiveFareRule(route.mode));
          final timeRule = modeTimeRules.containsKey(route.mode)
              ? modeTimeRules[route.mode]
              : (modeTimeRules[route.mode] =
                    await repository.getTravelTimeRule(route.mode));
          loaded = _LoadedRoute(
            route: route,
            stops: stops,
            gpxSegments: gpxSegments,
            isStopBased: route.mode.isStopBased || isP2p,
            fareRule: fareRule,
            timeRule: timeRule,
          );
          bridgeCandidatePool[route.id] = loaded;
        }
        const bridgeWalkCapKm = 0.6;
        if (loaded.isStopBased) {
          final m = _bestStopBasedMatch(
            origin: from,
            destination: to,
            stops: loaded.stops,
            gpxSegments: loaded.gpxSegments,
            maxWalkingKm: bridgeWalkCapKm,
          );
          if (m != null) {
            matches.add(
              _BridgeMatch(
                loaded: loaded,
                boardCoord: m.boardCoord,
                alightCoord: m.alightCoord,
                boardName: m.boardName,
                alightName: m.alightName,
                boardWalkKm: m.boardWalkKm,
                alightWalkKm: m.alightWalkKm,
                slicedTrack: m.slicedTrack,
                hasRealTrackGeometry: m.hasRealTrackGeometry,
              ),
            );
          }
        } else {
          final segs = loaded.gpxSegments.isNotEmpty
              ? loaded.gpxSegments
              : [
                  if (loaded.stops.length >= 2)
                    [
                      for (final s in loaded.stops)
                        LatLng(s.latitude!, s.longitude!),
                    ],
                ];
          _BridgeMatch? bestForRoute;
          var bestRouteWalk = double.infinity;
          for (final seg in segs) {
            final m = _bestHighwayPassByMatch(
              origin: from,
              destination: to,
              roadPoints: seg,
              stops: loaded.stops,
              routeName: route.name,
            );
            if (m == null) continue;
            if (m.boardWalkKm > bridgeWalkCapKm ||
                m.alightWalkKm > bridgeWalkCapKm ||
                m.boardWalkKm + m.alightWalkKm > bridgeWalkCapKm) {
              continue;
            }
            final walk = m.boardWalkKm + m.alightWalkKm;
            if (walk < bestRouteWalk) {
              bestRouteWalk = walk;
              bestForRoute = _BridgeMatch(
                loaded: loaded,
                boardCoord: m.boardCoord,
                alightCoord: m.alightCoord,
                boardName: m.boardName,
                alightName: m.alightName,
                boardWalkKm: m.boardWalkKm,
                alightWalkKm: m.alightWalkKm,
                slicedTrack: _sliceRoadPolyline(
                  roadPoints: seg,
                  boardSegmentIdx: m.boardSegmentIdx,
                  boardCoord: m.boardCoord,
                  alightSegmentIdx: m.alightSegmentIdx,
                  alightCoord: m.alightCoord,
                ),
                hasRealTrackGeometry: loaded.gpxSegments.isNotEmpty,
              );
            }
          }
          if (bestForRoute != null) {
            matches.add(bestForRoute);
          }
        }
      }
      matches.sort(
        (a, b) => (a.boardWalkKm + a.alightWalkKm).compareTo(
          b.boardWalkKm + b.alightWalkKm,
        ),
      );
      if (matches.length > 3) return matches.sublist(0, 3);
      return matches;
    }

    final bridgeMemo = <String, List<_BridgeMatch>>{};
    Future<List<_BridgeMatch>> lookupBridgeMatches(LatLng from, LatLng to) async {
      final memoKey =
          '${from.latitude.toStringAsFixed(4)},${from.longitude.toStringAsFixed(4)}'
          '->${to.latitude.toStringAsFixed(4)},${to.longitude.toStringAsFixed(4)}';
      return bridgeMemo[memoKey] ??= await findRouteBridgeMatches(from, to);
    }

    final maxBridgeSpanKm = math.max(15.0, directKm * 1.15);
    final pairGapDeg = request.maxTransfers >= 2
        ? math.max(0.05, math.min(maxBridgeSpanKm, 120.0) / 111.0)
        : 0.015;

    // Filter to routes that actually have reachable boarding/alighting anchors
    // BEFORE ranking and capping so passing routes with no nearby stop never
    // crowd out valid connecting routes.
    List<_LoadedRoute> rankAnchoredRoutes(
      List<_LoadedRoute> routes, {
      required bool isOrigin,
    }) {
      final anchored = <_LoadedRoute>[];
      final minWalkById = <String, double>{};
      for (final r in routes) {
        if (isOrigin) {
          final chains = originAnchors[r.route.id];
          if (chains == null || chains.isEmpty) continue;
          var best = double.infinity;
          for (final c in chains) {
            if (c.boardWalkKm < best) best = c.boardWalkKm;
          }
          minWalkById[r.route.id] = best;
          anchored.add(r);
        } else {
          final chains = destAnchors[r.route.id];
          if (chains == null || chains.isEmpty) continue;
          var best = double.infinity;
          for (final c in chains) {
            if (c.alightWalkKm < best) best = c.alightWalkKm;
          }
          minWalkById[r.route.id] = best;
          anchored.add(r);
        }
      }
      anchored.sort((a, b) {
        final prefA = request.preferredModes.contains(a.route.mode);
        final prefB = request.preferredModes.contains(b.route.mode);
        if (prefA != prefB) return prefA ? -1 : 1;
        final walkCmp = (minWalkById[a.route.id] ?? double.infinity).compareTo(
          minWalkById[b.route.id] ?? double.infinity,
        );
        if (walkCmp != 0) return walkCmp;
        return a.route.code.compareTo(b.route.code);
      });
      if (anchored.length <= 50) return anchored;
      return anchored.sublist(0, 50);
    }

    final limitedOriginRoutes = rankAnchoredRoutes(
      originRoutes,
      isOrigin: true,
    );
    final limitedDestRoutes = rankAnchoredRoutes(
      destRoutes,
      isOrigin: false,
    );
    var feasibleStitchedEmitted = 0;

    for (final rA in limitedOriginRoutes) {
      final chainsA = originAnchors[rA.route.id];
      if (chainsA == null) continue;
      for (final rB in limitedDestRoutes) {
        if (rA.route.id == rB.route.id) continue;
        final chainsB = destAnchors[rB.route.id];
        if (chainsB == null) continue;
        if (!_routesRoughlyNear(rA.route, rB.route, pad: pairGapDeg)) continue;

        var bestScore = double.infinity;
        ({
          _RouteBoardChain chainA,
          _TransferNode exitA,
          _RouteAlightChain chainB,
          _TransferNode entryB,
          double transferKm,
          TricycleZone? bridgeZone,
          _BridgeMatch? bridgeRoute,
        })? bestPair;

        // Track up to 3 unwalkable bridge candidates per (rA, rB) pair (closest span,
        // terminal-to-terminal, and closest exit->dest-origin) so multi-stop routes
        // always test hub terminals like SM Lipa -> PITX while staying O(1) via memoization.
        var bestBridgeSpanScore = double.infinity;
        var bestTerminalSpanScore = double.infinity;
        var bestOriginHubScore = double.infinity;
        ({
          _RouteBoardChain chainA,
          _TransferNode exitA,
          _RouteAlightChain chainB,
          _TransferNode entryB,
          double transferKm,
          double rideAKm,
          double rideBKm,
        })? bridgeCandidate;
        ({
          _RouteBoardChain chainA,
          _TransferNode exitA,
          _RouteAlightChain chainB,
          _TransferNode entryB,
          double transferKm,
          double rideAKm,
          double rideBKm,
        })? terminalBridgeCandidate;
        ({
          _RouteBoardChain chainA,
          _TransferNode exitA,
          _RouteAlightChain chainB,
          _TransferNode entryB,
          double transferKm,
          double rideAKm,
          double rideBKm,
        })? originHubBridgeCandidate;

        for (final cA in chainsA) {
          final minAccessWalk = originZones.isNotEmpty ? 0.0 : cA.boardWalkKm;
          if (minAccessWalk > request.maxWalkingKm) continue;
          for (final cB in chainsB) {
            final minEgressWalk = destZones.isNotEmpty ? 0.0 : cB.alightWalkKm;
            if (minAccessWalk + minEgressWalk > request.maxWalkingKm) {
              continue;
            }
            final exitsForPair = <_TransferNode>[...cA.exits];
            if (cA.segment != null && cA.boardSegIdx != null) {
              for (final en in cB.entries) {
                final projected = _projectTargetOntoRoad(en.coord, cA.segment!)
                    .where((h) => h.segmentIdx >= cA.boardSegIdx!)
                    .toList()
                  ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
                if (projected.isNotEmpty) {
                  final bestHit = projected.first;
                  if (HaversineDistanceService.computeHaversineKm(
                        cA.boardCoord.latitude,
                        cA.boardCoord.longitude,
                        bestHit.coord.latitude,
                        bestHit.coord.longitude,
                      ) >=
                      0.25) {
                    exitsForPair.add(
                      _TransferNode(
                        coord: bestHit.coord,
                        name: _roadsideLabel(
                          bestHit.coord,
                          stops: rA.stops,
                          routeName: rA.route.name,
                          isBoarding: false,
                        ),
                        segIdx: bestHit.segmentIdx,
                      ),
                    );
                  }
                }
              }
            }

            final entriesForPair = <_TransferNode>[...cB.entries];
            if (cB.segment != null && cB.alightSegIdx != null) {
              for (final ex in exitsForPair) {
                final projected = _projectTargetOntoRoad(ex.coord, cB.segment!)
                    .where((h) => h.segmentIdx <= cB.alightSegIdx!)
                    .toList()
                  ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
                if (projected.isNotEmpty) {
                  final bestHit = projected.first;
                  if (HaversineDistanceService.computeHaversineKm(
                        bestHit.coord.latitude,
                        bestHit.coord.longitude,
                        cB.alightCoord.latitude,
                        cB.alightCoord.longitude,
                      ) >=
                      0.25) {
                    entriesForPair.add(
                      _TransferNode(
                        coord: bestHit.coord,
                        name: _roadsideLabel(
                          bestHit.coord,
                          stops: rB.stops,
                          routeName: rB.route.name,
                          isBoarding: true,
                        ),
                        segIdx: bestHit.segmentIdx,
                      ),
                    );
                  }
                }
              }
            }

            if (request.maxTransfers >= 2 &&
                cA.exits.isNotEmpty &&
                cB.entries.isNotEmpty) {
              final termEx = cA.exits.last;
              final termEn = cB.entries.first;
              final termRideA = HaversineDistanceService.computeHaversineKm(
                cA.boardCoord.latitude,
                cA.boardCoord.longitude,
                termEx.coord.latitude,
                termEx.coord.longitude,
              );
              final termRideB = HaversineDistanceService.computeHaversineKm(
                termEn.coord.latitude,
                termEn.coord.longitude,
                cB.alightCoord.latitude,
                cB.alightCoord.longitude,
              );
              final termTrans = HaversineDistanceService.computeHaversineKm(
                termEx.coord.latitude,
                termEx.coord.longitude,
                termEn.coord.latitude,
                termEn.coord.longitude,
              );
              if (termRideA >= 0.25 &&
                  termRideB >= 0.25 &&
                  termTrans > maxTransferWalkKm &&
                  termTrans <= maxBridgeSpanKm &&
                  termRideA + termRideB + termTrans <= directKm * 2.5 + 10.0) {
                final tScore =
                    (cA.boardWalkKm + cB.alightWalkKm) * 20.0 +
                    termTrans +
                    termRideA +
                    termRideB;
                if (tScore < bestTerminalSpanScore) {
                  bestTerminalSpanScore = tScore;
                  terminalBridgeCandidate = (
                    chainA: cA,
                    exitA: termEx,
                    chainB: cB,
                    entryB: termEn,
                    transferKm: termTrans,
                    rideAKm: termRideA,
                    rideBKm: termRideB,
                  );
                }
              }
            }

            for (final ex in exitsForPair) {
              final rideAKm = HaversineDistanceService.computeHaversineKm(
                cA.boardCoord.latitude,
                cA.boardCoord.longitude,
                ex.coord.latitude,
                ex.coord.longitude,
              );
              if (rideAKm < 0.25) continue;

              for (final en in entriesForPair) {
                final transferKm = HaversineDistanceService.computeHaversineKm(
                  ex.coord.latitude,
                  ex.coord.longitude,
                  en.coord.latitude,
                  en.coord.longitude,
                );
                TricycleZone? bridgeZone;
                if (transferKm > maxTransferWalkKm) {
                  if (transferKm <= 2.5 && request.maxTransfers >= 2) {
                    bridgeZone = _sharedZone(
                      ex.coord,
                      en.coord,
                      tricycleZones,
                      zonePlaceMap,
                    );
                  }
                  if (bridgeZone == null) {
                    if (request.maxTransfers >= 2 &&
                        transferKm <= maxBridgeSpanKm) {
                      final rideBKm = HaversineDistanceService.computeHaversineKm(
                        en.coord.latitude,
                        en.coord.longitude,
                        cB.alightCoord.latitude,
                        cB.alightCoord.longitude,
                      );
                      if (rideBKm >= 0.25 &&
                          rideAKm + rideBKm + transferKm <=
                              directKm * 2.5 + 10.0) {
                        final spanScore =
                            (cA.boardWalkKm + cB.alightWalkKm) * 20.0 +
                            transferKm +
                            rideAKm +
                            rideBKm;
                        if (spanScore < bestBridgeSpanScore) {
                          bestBridgeSpanScore = spanScore;
                          bridgeCandidate = (
                            chainA: cA,
                            exitA: ex,
                            chainB: cB,
                            entryB: en,
                            transferKm: transferKm,
                            rideAKm: rideAKm,
                            rideBKm: rideBKm,
                          );
                        }
                        if (cB.entries.isNotEmpty &&
                            identical(en, cB.entries.first) &&
                            spanScore < bestOriginHubScore) {
                          bestOriginHubScore = spanScore;
                          originHubBridgeCandidate = (
                            chainA: cA,
                            exitA: ex,
                            chainB: cB,
                            entryB: en,
                            transferKm: transferKm,
                            rideAKm: rideAKm,
                            rideBKm: rideBKm,
                          );
                        }
                      }
                    }
                    continue;
                  }
                }

                final rideBKm = HaversineDistanceService.computeHaversineKm(
                  en.coord.latitude,
                  en.coord.longitude,
                  cB.alightCoord.latitude,
                  cB.alightCoord.longitude,
                );
                if (rideBKm < 0.25) continue;
                if (rideAKm + rideBKm > directKm * 2.5 + 6.0) {
                  continue;
                }

                final minWalkTotal =
                    minAccessWalk +
                    (bridgeZone != null ? 0.0 : transferKm) +
                    minEgressWalk;
                if (minWalkTotal > request.maxWalkingKm) continue;

                final walkTotal =
                    cA.boardWalkKm +
                    (bridgeZone != null ? 0.0 : transferKm) +
                    cB.alightWalkKm;
                final score =
                    walkTotal * 20.0 +
                    (bridgeZone != null ? 8.0 : 0.0) +
                    rideAKm +
                    rideBKm;
                if (score < bestScore) {
                  bestScore = score;
                  bestPair = (
                    chainA: cA,
                    exitA: ex,
                    chainB: cB,
                    entryB: en,
                    transferKm: transferKm,
                    bridgeZone: bridgeZone,
                    bridgeRoute: null,
                  );
                }
              }
            }
          }
        }

        if (bestPair == null && request.maxTransfers >= 2) {
          final probeCandidates = <({
            _RouteBoardChain chainA,
            _TransferNode exitA,
            _RouteAlightChain chainB,
            _TransferNode entryB,
            double transferKm,
            double rideAKm,
            double rideBKm,
          })>[
            ?terminalBridgeCandidate,
            ?bridgeCandidate,
            ?originHubBridgeCandidate,
          ];
          final seenKeys = <String>{};
          var bestBridgedScore = double.infinity;
          for (final bc in probeCandidates) {
            final probeKey =
                '${bc.exitA.coord.latitude.toStringAsFixed(4)},'
                '${bc.exitA.coord.longitude.toStringAsFixed(4)}->'
                '${bc.entryB.coord.latitude.toStringAsFixed(4)},'
                '${bc.entryB.coord.longitude.toStringAsFixed(4)}';
            if (!seenKeys.add(probeKey)) continue;
            final minAccessWalk =
                originZones.isNotEmpty ? 0.0 : bc.chainA.boardWalkKm;
            final minEgressWalk =
                destZones.isNotEmpty ? 0.0 : bc.chainB.alightWalkKm;
            final matches = await lookupBridgeMatches(
              bc.exitA.coord,
              bc.entryB.coord,
            );
            _BridgeMatch? chosenBridge;
            for (final m in matches) {
              if (m.loaded.route.id == rA.route.id ||
                  m.loaded.route.id == rB.route.id) {
                continue;
              }
              final minTotalWalk =
                  minAccessWalk +
                  m.boardWalkKm +
                  m.alightWalkKm +
                  minEgressWalk;
              if (minTotalWalk <= request.maxWalkingKm) {
                chosenBridge = m;
                break;
              }
            }
            if (chosenBridge == null) continue;
            final bScore =
                (bc.chainA.boardWalkKm +
                        chosenBridge.boardWalkKm +
                        chosenBridge.alightWalkKm +
                        bc.chainB.alightWalkKm) *
                    20.0 +
                bc.rideAKm +
                bc.transferKm +
                bc.rideBKm;
            if (bScore < bestBridgedScore) {
              bestBridgedScore = bScore;
              bestPair = (
                chainA: bc.chainA,
                exitA: bc.exitA,
                chainB: bc.chainB,
                entryB: bc.entryB,
                transferKm: bc.transferKm,
                bridgeZone: null,
                bridgeRoute: chosenBridge,
              );
            }
          }
        }

        if (feasibleStitchedEmitted >= 80) {
          return;
        }

        if (bestPair == null) continue;
        final cA = bestPair.chainA;
        final ex = bestPair.exitA;
        final cB = bestPair.chainB;
        final en = bestPair.entryB;

        final trackA = _sliceTrackForTransfer(
          loaded: rA,
          segment: cA.segment,
          fromIdx: cA.boardSegIdx,
          fromCoord: cA.boardCoord,
          toIdx: ex.segIdx,
          toCoord: ex.coord,
          fromStopIdx: cA.boardStopIdx,
          toStopIdx: ex.stopIdx,
        );
        final legA = await _buildRideLeg(
          loaded: rA,
          boardCoord: cA.boardCoord,
          alightCoord: ex.coord,
          boardName: cA.boardName,
          alightName: ex.name,
          slicedTrack: trackA.points,
          hasRealTrackGeometry: trackA.hasRealTrack,
          isReverse: false,
          passengerType: request.passengerType,
          fallbackFareRule: fallbackFareRule,
        );

        final trackB = _sliceTrackForTransfer(
          loaded: rB,
          segment: cB.segment,
          fromIdx: en.segIdx,
          fromCoord: en.coord,
          toIdx: cB.alightSegIdx,
          toCoord: cB.alightCoord,
          fromStopIdx: en.stopIdx,
          toStopIdx: cB.alightStopIdx,
        );
        final legB = await _buildRideLeg(
          loaded: rB,
          boardCoord: en.coord,
          alightCoord: cB.alightCoord,
          boardName: en.name,
          alightName: cB.alightName,
          slicedTrack: trackB.points,
          hasRealTrackGeometry: trackB.hasRealTrack,
          isReverse: false,
          passengerType: request.passengerType,
          fallbackFareRule: fallbackFareRule,
        );

        final midLegs = <TripPlanLeg>[];
        final midCitations = <String>[];
        if (bestPair.bridgeRoute != null) {
          final br = bestPair.bridgeRoute!;
          final walkToBr = await _buildWalkLeg(
            fromName: ex.name,
            toName: br.boardName,
            from: ex.coord,
            to: br.boardCoord,
            straightKm: br.boardWalkKm,
          );
          final bridgeRide = await _buildRideLeg(
            loaded: br.loaded,
            boardCoord: br.boardCoord,
            alightCoord: br.alightCoord,
            boardName: br.boardName,
            alightName: br.alightName,
            slicedTrack: br.slicedTrack,
            hasRealTrackGeometry: br.hasRealTrackGeometry,
            isReverse: false,
            passengerType: request.passengerType,
            fallbackFareRule: fallbackFareRule,
          );
          final walkFromBr = await _buildWalkLeg(
            fromName: br.alightName,
            toName: en.name,
            from: br.alightCoord,
            to: en.coord,
            straightKm: br.alightWalkKm,
          );
          midLegs.addAll([?walkToBr, bridgeRide.leg, ?walkFromBr]);
          midCitations.addAll([
            bridgeRide.routeCitation,
            bridgeRide.boardingCitation,
            if (bridgeRide.estimate.fareSource != null)
              bridgeRide.estimate.fareSource!,
          ]);
        } else if (bestPair.bridgeZone != null) {
          midLegs.add(
            _buildTricycleFeederLeg(
              fromName: ex.name,
              toName: en.name,
              from: ex.coord,
              to: en.coord,
              distanceKm: bestPair.transferKm,
              zone: bestPair.bridgeZone!,
              passengerType: request.passengerType,
              tricycleFareRule: tricycleFareRule,
              tricycleTimeRule: tricycleTimeRule,
            ),
          );
          midCitations.add('Tricycle zone: ${bestPair.bridgeZone!.name}');
        } else {
          final walkTransfer = await _buildWalkLeg(
            fromName: ex.name,
            toName: en.name,
            from: ex.coord,
            to: en.coord,
            straightKm: bestPair.transferKm,
          );
          if (walkTransfer != null) midLegs.add(walkTransfer);
        }

        final countBefore = candidates.length;
        await _emitAccessEgressVariants(
          request: request,
          candidates: candidates,
          nextOptionId: nextOptionId,
          coreLegs: [legA.leg, ...midLegs, legB.leg],
          coreCitations: [
            legA.routeCitation,
            legA.boardingCitation,
            if (legA.estimate.fareSource != null) legA.estimate.fareSource!,
            'Transfer: ${rA.route.code} -> ${rB.route.code} at ${ex.name}',
            ...midCitations,
            legB.routeCitation,
            legB.boardingCitation,
            if (legB.estimate.fareSource != null) legB.estimate.fareSource!,
          ],
          firstBoardCoord: cA.boardCoord,
          firstBoardName: cA.boardName,
          firstBoardWalkKm: cA.boardWalkKm,
          lastAlightCoord: cB.alightCoord,
          lastAlightName: cB.alightName,
          lastAlightWalkKm: cB.alightWalkKm,
          originZones: originZones,
          destZones: destZones,
          tricycleFareRule: tricycleFareRule,
          tricycleTimeRule: tricycleTimeRule,
        );
        for (var i = countBefore; i < candidates.length; i++) {
          if (candidates[i].walkingDistanceKm <= request.maxWalkingKm) {
            feasibleStitchedEmitted++;
          }
        }
      }
    }
  }

  static bool _routesRoughlyNear(
    JeepneyRoute a,
    JeepneyRoute b, {
    double pad = 0.015,
  }) {
    if (!a.hasBounds || !b.hasBounds) return true;
    return a.minLat! - pad <= b.maxLat! &&
        a.maxLat! + pad >= b.minLat! &&
        a.minLng! - pad <= b.maxLng! &&
        a.maxLng! + pad >= b.minLng!;
  }

  static TricycleZone? _sharedZone(
    LatLng a,
    LatLng b,
    List<TricycleZone> zones,
    Map<String, List<Place>> zonePlaceMap,
  ) {
    for (final zone in zones) {
      final places = zonePlaceMap[zone.id];
      if (places == null) continue;
      if (_nearestPlaceWithin(a, places, _zoneMatchRadiusKm) != null &&
          _nearestPlaceWithin(b, places, _zoneMatchRadiusKm) != null) {
        return zone;
      }
    }
    return null;
  }

  static List<_RouteBoardChain> _buildOriginChains(
    _LoadedRoute loaded,
    LatLng origin,
    double accessLimitKm,
  ) {
    final chains = <_RouteBoardChain>[];
    if (loaded.isStopBased) {
      if (loaded.stops.length < 2) return chains;
      final candidates = <({int idx, double distKm})>[];
      for (var i = 0; i < loaded.stops.length - 1; i++) {
        final s = loaded.stops[i];
        final d = HaversineDistanceService.computeHaversineKm(
          origin.latitude,
          origin.longitude,
          s.latitude!,
          s.longitude!,
        );
        if (d <= accessLimitKm) candidates.add((idx: i, distKm: d));
      }
      candidates.sort((a, b) => a.distKm.compareTo(b.distKm));
      for (final c in candidates.take(2)) {
        final boardStop = loaded.stops[c.idx];
        final exits = <_TransferNode>[
          for (var j = c.idx + 1; j < loaded.stops.length; j++)
            _TransferNode(
              coord: LatLng(
                loaded.stops[j].latitude!,
                loaded.stops[j].longitude!,
              ),
              name: loaded.stops[j].stopName,
              stopIdx: j,
            ),
        ];
        if (exits.isEmpty) continue;
        chains.add(
          _RouteBoardChain(
            boardCoord: LatLng(boardStop.latitude!, boardStop.longitude!),
            boardName: boardStop.stopName,
            boardWalkKm: c.distKm,
            boardStopIdx: c.idx,
            exits: exits,
          ),
        );
      }
      return chains;
    }

    final segs = loaded.gpxSegments.isNotEmpty
        ? loaded.gpxSegments
        : [
            if (loaded.stops.length >= 2)
              [for (final s in loaded.stops) LatLng(s.latitude!, s.longitude!)],
          ];
    for (final seg in segs) {
      if (seg.length < 2) continue;
      final hits = _projectTargetOntoRoad(origin, seg)
        ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
      if (hits.isEmpty || hits.first.distanceKm > accessLimitKm) continue;
      final b = hits.first;
      final exits = _sampleSegmentTransferNodes(
        seg: seg,
        stops: loaded.stops,
        routeName: loaded.route.name,
        minProgress: b.progress + 0.02,
      );
      if (exits.isEmpty) continue;
      chains.add(
        _RouteBoardChain(
          boardCoord: b.coord,
          boardName: _roadsideLabel(
            b.coord,
            stops: loaded.stops,
            routeName: loaded.route.name,
            isBoarding: true,
          ),
          boardWalkKm: b.distanceKm,
          segment: seg,
          boardSegIdx: b.segmentIdx,
          exits: exits,
        ),
      );
    }
    return chains;
  }

  static List<_RouteAlightChain> _buildDestChains(
    _LoadedRoute loaded,
    LatLng destination,
    double egressLimitKm,
  ) {
    final chains = <_RouteAlightChain>[];
    if (loaded.isStopBased) {
      if (loaded.stops.length < 2) return chains;
      final candidates = <({int idx, double distKm})>[];
      for (var i = 1; i < loaded.stops.length; i++) {
        final s = loaded.stops[i];
        final d = HaversineDistanceService.computeHaversineKm(
          s.latitude!,
          s.longitude!,
          destination.latitude,
          destination.longitude,
        );
        if (d <= egressLimitKm) candidates.add((idx: i, distKm: d));
      }
      candidates.sort((a, b) => a.distKm.compareTo(b.distKm));
      for (final c in candidates.take(2)) {
        final alightStop = loaded.stops[c.idx];
        final entries = <_TransferNode>[
          for (var j = 0; j < c.idx; j++)
            _TransferNode(
              coord: LatLng(
                loaded.stops[j].latitude!,
                loaded.stops[j].longitude!,
              ),
              name: loaded.stops[j].stopName,
              stopIdx: j,
            ),
        ];
        if (entries.isEmpty) continue;
        chains.add(
          _RouteAlightChain(
            alightCoord: LatLng(alightStop.latitude!, alightStop.longitude!),
            alightName: alightStop.stopName,
            alightWalkKm: c.distKm,
            alightStopIdx: c.idx,
            entries: entries,
          ),
        );
      }
      return chains;
    }

    final segs = loaded.gpxSegments.isNotEmpty
        ? loaded.gpxSegments
        : [
            if (loaded.stops.length >= 2)
              [for (final s in loaded.stops) LatLng(s.latitude!, s.longitude!)],
          ];
    for (final seg in segs) {
      if (seg.length < 2) continue;
      final hits = _projectTargetOntoRoad(destination, seg)
        ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
      if (hits.isEmpty || hits.first.distanceKm > egressLimitKm) continue;
      final a = hits.first;
      final entries = _sampleSegmentTransferNodes(
        seg: seg,
        stops: loaded.stops,
        routeName: loaded.route.name,
        maxProgress: a.progress - 0.02,
      );
      if (entries.isEmpty) continue;
      chains.add(
        _RouteAlightChain(
          alightCoord: a.coord,
          alightName: _roadsideLabel(
            a.coord,
            stops: loaded.stops,
            routeName: loaded.route.name,
            isBoarding: false,
          ),
          alightWalkKm: a.distanceKm,
          segment: seg,
          alightSegIdx: a.segmentIdx,
          entries: entries,
        ),
      );
    }
    return chains;
  }

  static List<_TransferNode> _sampleSegmentTransferNodes({
    required List<LatLng> seg,
    required List<RouteStop> stops,
    required String routeName,
    double? minProgress,
    double? maxProgress,
  }) {
    final nodes = <_TransferNode>[];
    var accDistKm = 0.0;
    for (var i = 0; i < seg.length; i++) {
      final p = i.toDouble();
      if (i > 0) {
        accDistKm += HaversineDistanceService.computeHaversineKm(
          seg[i - 1].latitude,
          seg[i - 1].longitude,
          seg[i].latitude,
          seg[i].longitude,
        );
      }
      final validMin = minProgress == null || p >= minProgress;
      final validMax = maxProgress == null || p <= maxProgress;
      if (validMin && validMax && (i == 0 || i == seg.length - 1 || accDistKm >= 0.4)) {
        accDistKm = 0.0;
        nodes.add(
          _TransferNode(
            coord: seg[i],
            name: _roadsideLabel(
              seg[i],
              stops: stops,
              routeName: routeName,
              isBoarding: minProgress == null,
            ),
            segIdx: i,
          ),
        );
      }
    }
    return nodes;
  }

  static ({List<LatLng> points, bool hasRealTrack}) _sliceTrackForTransfer({
    required _LoadedRoute loaded,
    required List<LatLng>? segment,
    required int? fromIdx,
    required LatLng fromCoord,
    required int? toIdx,
    required LatLng toCoord,
    required int? fromStopIdx,
    required int? toStopIdx,
  }) {
    if (segment != null && fromIdx != null && toIdx != null) {
      return (
        points: _sliceRoadPolyline(
          roadPoints: segment,
          boardSegmentIdx: fromIdx,
          boardCoord: fromCoord,
          alightSegmentIdx: toIdx,
          alightCoord: toCoord,
        ),
        hasRealTrack: loaded.gpxSegments.isNotEmpty,
      );
    }
    for (final seg in loaded.gpxSegments) {
      if (seg.length < 2) continue;
      final bHits = _projectTargetOntoRoad(fromCoord, seg)
        ..sort((x, y) => x.distanceKm.compareTo(y.distanceKm));
      final aHits = _projectTargetOntoRoad(toCoord, seg)
        ..sort((x, y) => x.distanceKm.compareTo(y.distanceKm));
      if (bHits.isEmpty || aHits.isEmpty) continue;
      final bBest = bHits.first;
      final aBest = aHits.first;
      if (bBest.distanceKm <= 0.5 &&
          aBest.distanceKm <= 0.5 &&
          bBest.progress < aBest.progress - 1e-4) {
        return (
          points: _sliceRoadPolyline(
            roadPoints: seg,
            boardSegmentIdx: bBest.segmentIdx,
            boardCoord: fromCoord,
            alightSegmentIdx: aBest.segmentIdx,
            alightCoord: toCoord,
          ),
          hasRealTrack: true,
        );
      }
    }
    if (fromStopIdx != null && toStopIdx != null && fromStopIdx <= toStopIdx) {
      return (
        points: [
          for (var k = fromStopIdx; k <= toStopIdx; k++)
            LatLng(loaded.stops[k].latitude!, loaded.stops[k].longitude!),
        ],
        hasRealTrack: false,
      );
    }
    return (points: [fromCoord, toCoord], hasRealTrack: false);
  }
}

class _LoadedRoute {
  const _LoadedRoute({
    required this.route,
    required this.stops,
    required this.gpxSegments,
    required this.isStopBased,
    required this.fareRule,
    required this.timeRule,
  });

  final JeepneyRoute route;
  final List<RouteStop> stops;
  final List<List<LatLng>> gpxSegments;
  final bool isStopBased;
  final FareRule? fareRule;
  final TravelTimeRule? timeRule;
}

class _TransferNode {
  const _TransferNode({
    required this.coord,
    required this.name,
    this.stopIdx,
    this.segIdx,
  });

  final LatLng coord;
  final String name;
  final int? stopIdx;
  final int? segIdx;
}

class _RouteBoardChain {
  const _RouteBoardChain({
    required this.boardCoord,
    required this.boardName,
    required this.boardWalkKm,
    required this.exits,
    this.boardStopIdx,
    this.segment,
    this.boardSegIdx,
  });

  final LatLng boardCoord;
  final String boardName;
  final double boardWalkKm;
  final List<_TransferNode> exits;
  final int? boardStopIdx;
  final List<LatLng>? segment;
  final int? boardSegIdx;
}

class _RouteAlightChain {
  const _RouteAlightChain({
    required this.alightCoord,
    required this.alightName,
    required this.alightWalkKm,
    required this.entries,
    this.alightStopIdx,
    this.segment,
    this.alightSegIdx,
  });

  final LatLng alightCoord;
  final String alightName;
  final double alightWalkKm;
  final List<_TransferNode> entries;
  final int? alightStopIdx;
  final List<LatLng>? segment;
  final int? alightSegIdx;
}

class _BridgeMatch {
  const _BridgeMatch({
    required this.loaded,
    required this.boardCoord,
    required this.alightCoord,
    required this.boardName,
    required this.alightName,
    required this.boardWalkKm,
    required this.alightWalkKm,
    required this.slicedTrack,
    required this.hasRealTrackGeometry,
  });

  final _LoadedRoute loaded;
  final LatLng boardCoord;
  final LatLng alightCoord;
  final String boardName;
  final String alightName;
  final double boardWalkKm;
  final double alightWalkKm;
  final List<LatLng> slicedTrack;
  final bool hasRealTrackGeometry;
}
