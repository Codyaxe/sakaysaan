import 'dart:math' as math;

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

abstract interface class DistanceService {
  Future<DistanceResult?> getDistance(Place origin, Place destination);
}

class HaversineDistanceService implements DistanceService {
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
