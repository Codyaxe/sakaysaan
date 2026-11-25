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

  Map<String, dynamic> toJson() {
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

  Map<String, dynamic> toJson() {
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
      'legs': [for (final leg in legs) leg.toJson()],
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

  Map<String, dynamic> toJson() {
    return {
      'options': [for (final opt in options) opt.toJson()],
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

    // 1. Walk-only candidate (always evaluated; filtered by maxWalkingKm).
    final walkRoute = await roadRouteService.getRoadRoute(
      origin: request.origin,
      destination: request.destination,
      profile: 'foot-walking',
    );
    final walkKm =
        walkRoute.distanceKm ??
        _polylineDistanceKm(
          walkRoute.points,
          fallbackStart: request.origin,
          fallbackEnd: request.destination,
        );
    final walkMins =
        walkRoute.durationMinutes ??
        _minutesFromDistance(walkKm, _walkSpeedKmh);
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
            distanceKm: walkKm,
            durationMinutes: walkMins,
            fare: 0.0,
            isEstimate: !walkRoute.isRoadRouted,
            polyline: walkRoute.points.length >= 2
                ? walkRoute.points
                : [request.origin, request.destination],
            source: walkRoute.isRoadRouted
                ? 'OpenRouteService'
                : 'Haversine fallback',
          ),
        ],
        totalFarePhp: 0.0,
        totalDistanceKm: walkKm,
        totalDurationMinutes: walkMins,
        walkingDistanceKm: walkKm,
        transfers: 0,
        fareIsEstimate: false,
        citations: [
          walkRoute.isRoadRouted
              ? 'OpenRouteService foot-walking route'
              : 'Walk straight-line estimate',
        ],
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

      final trikeRoute = await roadRouteService.getRoadRoute(
        origin: request.origin,
        destination: request.destination,
        profile: 'driving-car',
      );
      final trikeKm =
          trikeRoute.distanceKm ??
          _polylineDistanceKm(
            trikeRoute.points,
            fallbackStart: request.origin,
            fallbackEnd: request.destination,
          );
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
          trikeRoute.durationMinutes ??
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
              polyline: trikeRoute.points.length >= 2
                  ? trikeRoute.points
                  : [request.origin, request.destination],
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

    // 3. Evaluate all catalog routes using mode-specific boarding basis:
    // - Flexible-route (Jeepney, non-P2P): hail/alight at nearest roadside point along the passing corridor.
    // - Stop-based (Bus, UV Express/Share Taxi, Ferry, Motorboat, Rail, Train, Tricycle, Van, P2P):
    //   board and alight strictly at defined stops, stations, terminals, or ports.
    for (final route in jeepneyRoutes) {
      final rawStops = await repository.getRouteStops(route.id);
      final stops = rawStops.where((s) => s.hasCoordinates).toList();
      final isP2p =
          route.name.toLowerCase().contains('p2p') ||
          route.code.toLowerCase().contains('p2p');
      final isStopBasedRoute = route.mode.isStopBased || isP2p;
      final gpxSegments =
          await routeGeometryStore?.getRouteSegments(route.id) ?? const [];

      final routeFareRule = modeFareRules.containsKey(route.mode)
          ? modeFareRules[route.mode]
          : (modeFareRules[route.mode] =
                await repository.getActiveFareRule(route.mode));
      final routeTimeRule = modeTimeRules.containsKey(route.mode)
          ? modeTimeRules[route.mode]
          : (modeTimeRules[route.mode] =
                await repository.getTravelTimeRule(route.mode));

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

      if (isStopBasedRoute) {
        final stopMatch = _bestStopBasedMatch(
          origin: request.origin,
          destination: request.destination,
          stops: stops,
          gpxSegments: gpxSegments,
          maxWalkingKm: request.maxWalkingKm,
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
        final baseSegments = gpxSegments.isNotEmpty
            ? gpxSegments
            : [
                if (stops.length >= 2)
                  [for (final s in stops) LatLng(s.latitude!, s.longitude!)],
              ];
        if (baseSegments.isEmpty) continue;

        final hasRealHighwayGeometry = gpxSegments.isNotEmpty;
        // Evaluate each contiguous GPX segment independently so disjoint gaps
        // never create fake shortcut jumps.
        for (final seg in baseSegments) {
          if (seg.length < 2) continue;
          final match = _bestHighwayPassByMatch(
            origin: request.origin,
            destination: request.destination,
            roadPoints: seg,
            stops: stops,
            routeName: route.name,
          );
          if (match == null) continue;
          if (match.boardWalkKm > request.maxWalkingKm ||
              match.alightWalkKm > request.maxWalkingKm) {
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
        final boardCoord = match.boardCoord;
        final alightCoord = match.alightCoord;

        // Access walk: from user's spot to boarding stop or roadside hail point.
        final accessWalkRoute = match.boardWalkKm > 0.02
            ? await roadRouteService.getRoadRoute(
                origin: request.origin,
                destination: boardCoord,
                profile: 'foot-walking',
              )
            : null;
        final boardWalkKm =
            accessWalkRoute?.distanceKm ?? match.boardWalkKm;
        final boardWalkMins =
            accessWalkRoute?.durationMinutes ??
            _minutesFromDistance(boardWalkKm, _walkSpeedKmh);
        final boardWalkPts =
            accessWalkRoute != null && accessWalkRoute.points.length >= 2
                ? accessWalkRoute.points
                : [request.origin, boardCoord];

        // Egress walk: from alighting stop or roadside drop-off to final destination.
        final egressWalkRoute = match.alightWalkKm > 0.02
            ? await roadRouteService.getRoadRoute(
                origin: alightCoord,
                destination: request.destination,
                profile: 'foot-walking',
              )
            : null;
        final alightWalkKm =
            egressWalkRoute?.distanceKm ?? match.alightWalkKm;
        final alightWalkMins =
            egressWalkRoute?.durationMinutes ??
            _minutesFromDistance(alightWalkKm, _walkSpeedKmh);
        final alightWalkPts =
            egressWalkRoute != null && egressWalkRoute.points.length >= 2
                ? egressWalkRoute.points
                : [alightCoord, request.destination];

        // Re-check true street-walk distance against maxWalkingKm early.
        if (boardWalkKm + alightWalkKm > request.maxWalkingKm) {
          continue;
        }

        List<LatLng> ridePolyline = match.slicedTrack;
        double rideKm = _polylineDistanceKm(
          match.slicedTrack,
          fallbackStart: boardCoord,
          fallbackEnd: alightCoord,
        );
        double? roadDurationMins;
        var isRoadSnapped = match.hasRealTrackGeometry;

        if (!match.hasRealTrackGeometry && _usesRoadNetwork(route.mode)) {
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

        final jeepEstimate = _estimateLegFare(
          originName: match.boardName,
          origin: boardCoord,
          destName: match.alightName,
          dest: alightCoord,
          mode: route.mode,
          passengerType: request.passengerType,
          distanceKm: rideKm,
          activeFareRule: routeFareRule ?? jeepneyFareRule,
          travelTimeRule: routeTimeRule,
          originIsSample: route.isSample,
        );
        final rideMins =
            jeepEstimate.travelTimeMinutes ??
            roadDurationMins ??
            _minutesFromDistance(rideKm, _jeepneySpeedKmh);

        final effectiveRoute = match.isReverse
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

        final jeepLeg = TripPlanLeg(
          mode: PlannedLegMode.jeepney,
          fromName: match.boardName,
          toName: match.alightName,
          from: boardCoord,
          to: alightCoord,
          distanceKm: rideKm,
          durationMinutes: rideMins,
          fare: jeepEstimate.fare,
          isEstimate:
              !isRoadSnapped ||
              jeepEstimate.pricingSource == FarePricingSource.fareRule,
          polyline: ridePolyline,
          jeepneyRoute: effectiveRoute,
          fareNote: jeepEstimate.fareMessage ?? jeepEstimate.discountNote,
          source: route.source,
          lastVerified: route.lastVerified,
          isSample: route.isSample,
        );

        final alightLegs = <TripPlanLeg>[
          if (alightWalkKm > 0.02)
            TripPlanLeg(
              mode: PlannedLegMode.walk,
              fromName: match.alightName,
              toName: request.destinationName,
              from: alightCoord,
              to: request.destination,
              distanceKm: alightWalkKm,
              durationMinutes: alightWalkMins,
              fare: 0.0,
              isEstimate: false,
              polyline: alightWalkPts,
            ),
        ];

        // Variant 3a: Walk to stop or roadside hail point -> Transit ride -> Walk to destination
        final walkAccessLegs = <TripPlanLeg>[
          if (boardWalkKm > 0.02)
            TripPlanLeg(
              mode: PlannedLegMode.walk,
              fromName: request.originName,
              toName: match.boardName,
              from: request.origin,
              to: boardCoord,
              distanceKm: boardWalkKm,
              durationMinutes: boardWalkMins,
              fare: 0.0,
              isEstimate: false,
              polyline: boardWalkPts,
            ),
        ];
        final walkJeepLegs = [...walkAccessLegs, jeepLeg, ...alightLegs];
        final routeCitation = isStopBasedRoute
            ? '${route.mode.label} route ${effectiveRoute.code}: ${effectiveRoute.name}'
            : 'Jeepney route ${effectiveRoute.code}: ${effectiveRoute.name}';
        final boardingCitation = isStopBasedRoute
            ? 'Stop boarding: ${match.boardName} -> ${match.alightName}'
            : 'Highway boarding: ${match.boardName} -> ${match.alightName}';
        candidates.add(
          _assembleOption(
            optionId: 'opt_${++optSeq}',
            originName: request.originName,
            origin: request.origin,
            destinationName: request.destinationName,
            destination: request.destination,
            legs: walkJeepLegs,
            citations: [
              routeCitation,
              boardingCitation,
              if (jeepEstimate.fareSource != null) jeepEstimate.fareSource!,
            ],
          ),
        );

        // Variant 3b: Tricycle to stop or passing highway -> Transit ride -> Walk
        if (boardWalkKm > 0.25) {
          for (final zone in tricycleZones) {
            final places = zonePlaceMap[zone.id];
            if (places == null) continue;
            if (_nearestPlaceWithin(
                  request.origin,
                  places,
                  _zoneMatchRadiusKm,
                ) ==
                null) {
              continue;
            }
            final trikeEstimate = _estimateLegFare(
              originName: request.originName,
              origin: request.origin,
              destName: match.boardName,
              dest: boardCoord,
              mode: TransportMode.tricycle,
              passengerType: request.passengerType,
              distanceKm: boardWalkKm,
              activeFareRule: tricycleFareRule,
              travelTimeRule: tricycleTimeRule,
              originIsSample: zone.isSample,
            );
            final trikeMins =
                trikeEstimate.travelTimeMinutes ??
                _minutesFromDistance(boardWalkKm, _tricycleSpeedKmh);
            final trikeToBoard = TripPlanLeg(
              mode: PlannedLegMode.tricycle,
              fromName: request.originName,
              toName: match.boardName,
              from: request.origin,
              to: boardCoord,
              distanceKm: boardWalkKm,
              durationMinutes: trikeMins,
              fare: trikeEstimate.fare,
              isEstimate: true,
              polyline: [request.origin, boardCoord],
              tricycleZoneName: zone.name,
              fareNote: trikeEstimate.fareMessage ?? trikeEstimate.discountNote,
              source: zone.source,
              lastVerified: zone.lastVerified,
              isSample: zone.isSample,
            );
            candidates.add(
              _assembleOption(
                optionId: 'opt_${++optSeq}',
                originName: request.originName,
                origin: request.origin,
                destinationName: request.destinationName,
                destination: request.destination,
                legs: [trikeToBoard, jeepLeg, ...alightLegs],
                citations: [
                  'Tricycle zone: ${zone.name}',
                  routeCitation,
                  if (jeepEstimate.fareSource != null) jeepEstimate.fareSource!,
                ],
              ),
            );
          }
        }
      }
    }

    // Apply hard constraints (walking limit, transfer limit, optional budget).
    var walkRejected = 0;
    var transferRejected = 0;
    var budgetRejected = 0;
    final feasible = <TripPlanOption>[];

    for (final opt in candidates) {
      if (opt.walkingDistanceKm > request.maxWalkingKm) {
        walkRejected++;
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
      String reason = 'No local transit route found connecting these points within constraints.';
      String relaxation = 'Try selecting points closer to a jeepney route or tricycle zone.';
      if (walkRejected > 0 && transferRejected == 0 && budgetRejected == 0) {
        reason =
            'All found options exceed the maximum walking distance of ${request.maxWalkingKm.toStringAsFixed(2)} km.';
        relaxation = 'Increase max walking distance to see transit options.';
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
    );
    final topOptions = labeled.length > 5 ? labeled.sublist(0, 5) : labeled;
    final allCitations = <String>{
      for (final opt in topOptions) ...opt.citations,
    }.toList();

    return TripPlanResult(
      options: topOptions,
      citations: allCitations,
    );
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
  }) {
    if (stops.length < 2) return null;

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
      if (boardWalkKm > maxWalkingKm) continue;

      for (var j = i + 1; j < stops.length; j++) {
        final a = stops[j];
        if (!a.hasCoordinates) continue;
        final alightWalkKm = HaversineDistanceService.computeHaversineKm(
          a.latitude!,
          a.longitude!,
          destination.latitude,
          destination.longitude,
        );
        if (alightWalkKm > maxWalkingKm) continue;
        if (boardWalkKm + alightWalkKm > maxWalkingKm) continue;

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
  }) {
    if (options.isEmpty) return options;
    final ratio = moneyVsSpeedRatio.clamp(0.0, 1.0).toDouble();
    final fareWeight = (1.0 - ratio) * 1.6;
    final timeWeight = 0.3 + ratio * 1.5;
    double weightedScore(TripPlanOption o) {
      final prefBonus =
          preferredModes.isNotEmpty && _matchesPreferredModes(o, preferredModes)
          ? -40.0
          : 0.0;
      return ((o.totalFarePhp ?? 25.0) * fareWeight) +
          (o.totalDurationMinutes * timeWeight) +
          (o.transfers * 5.0) +
          (o.walkingDistanceKm * 6.0) +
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
}
