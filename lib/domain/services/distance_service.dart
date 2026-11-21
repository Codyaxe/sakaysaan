import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/data_models.dart';

class DistanceResult {
  const DistanceResult({
    required this.distanceKm,
    required this.label,
    required this.isStraightLineEstimate,
  });

  final double distanceKm;
  final String label;
  final bool isStraightLineEstimate;
}

enum RoadRouteFailureKind {
  none,
  offline,
  missingApiKey,
  rateLimited,
  noRouteFound,
  error,
}

class RoadRouteResult {
  const RoadRouteResult({
    required this.points,
    required this.isRoadRouted,
    this.statusMessage,
    this.distanceKm,
    this.durationMinutes,
    this.failureKind = RoadRouteFailureKind.none,
  });

  final List<LatLng> points;
  final bool isRoadRouted;
  final String? statusMessage;
  final double? distanceKm;
  final double? durationMinutes;
  final RoadRouteFailureKind failureKind;

  bool get isHardFailure =>
      failureKind == RoadRouteFailureKind.offline ||
      failureKind == RoadRouteFailureKind.rateLimited ||
      failureKind == RoadRouteFailureKind.noRouteFound ||
      failureKind == RoadRouteFailureKind.error;
}

abstract interface class DistanceService {
  Future<DistanceResult?> getDistance(Place origin, Place destination);
}

abstract interface class RoadRouteService {
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  });
}

class GeocodingSearchResult {
  const GeocodingSearchResult({
    required this.places,
    this.statusMessage,
    this.isOfflineOrUnavailable = false,
  });

  final List<Place> places;
  final String? statusMessage;
  final bool isOfflineOrUnavailable;
}

abstract interface class GeocodingService {
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  });
}

class NoOpGeocodingService implements GeocodingService {
  const NoOpGeocodingService();

  @override
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  }) async {
    return const GeocodingSearchResult(places: []);
  }
}

class HaversineDistanceService
    implements DistanceService, RoadRouteService {
  const HaversineDistanceService();

  static const double _earthRadiusKm = 6371.0;

  @override
  Future<DistanceResult?> getDistance(Place origin, Place destination) async {
    if (!origin.hasCoordinates || !destination.hasCoordinates) {
      return null;
    }

    final distanceKm = computeHaversineKm(
      origin.latitude!,
      origin.longitude!,
      destination.latitude!,
      destination.longitude!,
    );

    return DistanceResult(
      distanceKm: distanceKm,
      label: 'straight-line estimate',
      isStraightLineEstimate: true,
    );
  }

  @override
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  }) async {
    final km = computeHaversineKm(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    return RoadRouteResult(
      points: [origin, destination],
      isRoadRouted: false,
      distanceKm: km,
      statusMessage: 'Showing straight-line estimate.',
    );
  }

  static double computeHaversineKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);
    final radLat1 = _degreesToRadians(lat1);
    final radLat2 = _degreesToRadians(lat2);

    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(radLat1) *
            math.cos(radLat2) *
            math.pow(math.sin(dLon / 2), 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusKm * c;
  }

  static double _degreesToRadians(double degrees) => degrees * math.pi / 180.0;
}
