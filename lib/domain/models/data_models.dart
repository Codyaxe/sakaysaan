enum TransportMode {
  jeepney('jeepney', 'Jeepney'),
  bus('bus', 'Bus'),
  ferry('ferry', 'Ferry'),
  lightRail('light_rail', 'Light Rail'),
  motorboat('motorboat', 'Motorboat'),
  railway('railway', 'Railway'),
  shareTaxi('share_taxi', 'Share Taxi'),
  subway('subway', 'Subway'),
  train('train', 'Train'),
  tricycle('tricycle', 'Tricycle'),
  van('van', 'Van');

  const TransportMode(this.value, this.label);

  final String value;
  final String label;

  /// Only jeepneys follow flexible-route boarding along road corridors.
  /// All other modes board and alight at defined stops, terminals, ports, or stations.
  bool get isFlexibleCorridor => this == TransportMode.jeepney;
  bool get isStopBased => !isFlexibleCorridor;

  static TransportMode? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase().replaceAll(' ', '_');
    for (final mode in TransportMode.values) {
      if (mode.value == normalized) return mode;
    }
    return null;
  }
}

enum FareType {
  distanceBased('distance_based', 'Distance-based'),
  flat('flat', 'Flat');

  const FareType(this.value, this.label);

  final String value;
  final String label;

  static FareType? tryParse(String? raw) {
    if (raw == null) return null;
    for (final type in FareType.values) {
      if (type.value == raw) return type;
    }
    return null;
  }
}

enum FareConfidence {
  official('official', 'Official'),
  operatorPublished('operator_published', 'Operator'),
  estimated('estimated', 'Estimated');

  const FareConfidence(this.value, this.label);

  final String value;
  final String label;

  static FareConfidence tryParse(String? raw) {
    if (raw == null) return FareConfidence.estimated;
    final norm = raw.trim().toLowerCase().replaceAll(' ', '_');
    for (final c in FareConfidence.values) {
      if (c.value == norm) return c;
    }
    return FareConfidence.estimated;
  }
}

enum PassengerType {
  regular('Regular'),
  discounted('Discounted');

  const PassengerType(this.label);

  final String label;
}

class CommutePreferences {
  const CommutePreferences({
    this.maxBudgetPhp,
    this.preferredModes = const <TransportMode>{},
    this.moneyVsSpeedRatio = 0.5,
    this.maxWalkingKm = 1.2,
  });

  /// Optional maximum fare budget per trip in PHP (null = no cap).
  final double? maxBudgetPhp;

  /// Preferred vehicle modes (empty = any vehicle type).
  final Set<TransportMode> preferredModes;

  /// 0.0 = prioritize cheapest fare, 0.5 = balanced, 1.0 = prioritize fastest travel time.
  final double moneyVsSpeedRatio;

  /// Maximum acceptable walking distance in km before preferring rides/transfers.
  final double maxWalkingKm;

  int get maxWalkingMinutes => ((maxWalkingKm / 5.0) * 60.0).round();

  String get walkingThresholdLabel =>
      'Up to ${maxWalkingKm.toStringAsFixed(1)} km (~$maxWalkingMinutes min walk)';

  String get preferenceLabel {
    if (moneyVsSpeedRatio <= 0.33) return 'Cheapest (Save Money)';
    if (moneyVsSpeedRatio >= 0.67) return 'Fastest (Save Time)';
    return 'Balanced (Money & Speed)';
  }

  CommutePreferences copyWith({
    double? maxBudgetPhp,
    bool clearMaxBudget = false,
    Set<TransportMode>? preferredModes,
    double? moneyVsSpeedRatio,
    double? maxWalkingKm,
  }) {
    return CommutePreferences(
      maxBudgetPhp: clearMaxBudget ? null : (maxBudgetPhp ?? this.maxBudgetPhp),
      preferredModes: preferredModes ?? this.preferredModes,
      moneyVsSpeedRatio: moneyVsSpeedRatio ?? this.moneyVsSpeedRatio,
      maxWalkingKm: maxWalkingKm ?? this.maxWalkingKm,
    );
  }
}

class BoundingBox {
  const BoundingBox({
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
  });

  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;

  bool contains(double lat, double lng) {
    return lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;
  }
}

class DataMeta {
  const DataMeta({
    required this.dataVersion,
    required this.boundingBox,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String dataVersion;
  final BoundingBox boundingBox;
  final String? source;
  final String? lastVerified;
  final bool isSample;
}

class Place {
  const Place({
    required this.id,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final String name;
  final String? category;
  final double? latitude;
  final double? longitude;
  final String source;
  final String lastVerified;
  final bool isSample;

  bool get hasCoordinates => latitude != null && longitude != null;
}

class JeepneyRoute {
  const JeepneyRoute({
    required this.id,
    required this.code,
    required this.name,
    required this.origin,
    required this.destination,
    required this.notes,
    required this.source,
    required this.lastVerified,
    required this.isSample,
    this.mode = TransportMode.jeepney,
    this.minLat,
    this.maxLat,
    this.minLng,
    this.maxLng,
  });

  final String id;
  final String code;
  final String name;
  final String origin;
  final String destination;
  final String? notes;
  final String source;
  final String lastVerified;
  final bool isSample;
  final TransportMode mode;
  final double? minLat;
  final double? maxLat;
  final double? minLng;
  final double? maxLng;

  bool get hasBounds =>
      minLat != null && maxLat != null && minLng != null && maxLng != null;

  bool intersectsBounds(BoundingBox bounds) {
    if (!hasBounds) return true;
    return maxLat! >= bounds.minLat &&
        minLat! <= bounds.maxLat &&
        maxLng! >= bounds.minLng &&
        minLng! <= bounds.maxLng;
  }
}

class RouteStop {
  const RouteStop({
    required this.id,
    required this.routeId,
    required this.stopOrder,
    required this.stopName,
    required this.latitude,
    required this.longitude,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final String routeId;
  final int stopOrder;
  final String stopName;
  final double? latitude;
  final double? longitude;
  final String? source;
  final String? lastVerified;
  final bool isSample;

  bool get hasCoordinates => latitude != null && longitude != null;
}

class TricycleZone {
  const TricycleZone({
    required this.id,
    required this.name,
    required this.description,
    required this.boundaryNotes,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final String name;
  final String? description;
  final String? boundaryNotes;
  final String source;
  final String lastVerified;
  final bool isSample;
}

class TricycleZonePlace {
  const TricycleZonePlace({
    required this.id,
    required this.zoneId,
    required this.placeId,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final String zoneId;
  final String placeId;
  final String? source;
  final String? lastVerified;
  final bool isSample;
}

class FareRule {
  const FareRule({
    required this.id,
    required this.mode,
    required this.fareType,
    required this.baseFare,
    required this.baseDistanceKm,
    required this.perAdditionalKm,
    required this.discountPct,
    required this.effectiveDate,
    required this.source,
    required this.lastVerified,
    required this.isSample,
    this.serviceClass = 'default',
    this.serviceLabel,
    this.maxBaseFare,
    this.maxPerAdditionalKm,
    this.isDefault = true,
    this.confidence = FareConfidence.estimated,
    this.sourceUrl,
  });

  final String id;
  final TransportMode mode;
  final FareType fareType;
  final double baseFare;
  final double? baseDistanceKm;
  final double? perAdditionalKm;
  final double? discountPct;
  final String effectiveDate;
  final String source;
  final String lastVerified;
  final bool isSample;
  final String serviceClass;
  final String? serviceLabel;
  final double? maxBaseFare;
  final double? maxPerAdditionalKm;
  final bool isDefault;
  final FareConfidence confidence;
  final String? sourceUrl;

  bool get isRange =>
      (maxBaseFare != null && maxBaseFare! > baseFare) ||
      (maxPerAdditionalKm != null &&
          perAdditionalKm != null &&
          maxPerAdditionalKm! > perAdditionalKm!);
}

class FixedFare {
  const FixedFare({
    required this.id,
    required this.mode,
    required this.originPlaceId,
    required this.destinationPlaceId,
    required this.fare,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final TransportMode mode;
  final String originPlaceId;
  final String destinationPlaceId;
  final double fare;
  final String source;
  final String lastVerified;
  final bool isSample;
}

class FareHistoryItem {
  const FareHistoryItem({
    required this.id,
    required this.mode,
    required this.oldFare,
    required this.newFare,
    required this.effectiveDate,
    required this.announcementText,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final TransportMode mode;
  final double? oldFare;
  final double? newFare;
  final String effectiveDate;
  final String announcementText;
  final String source;
  final String? lastVerified;
  final bool isSample;
}

class TravelTimeRule {
  const TravelTimeRule({
    required this.id,
    required this.mode,
    required this.avgSpeedKmh,
    required this.notes,
    required this.source,
    required this.lastVerified,
    required this.isSample,
  });

  final String id;
  final TransportMode mode;
  final double avgSpeedKmh;
  final String? notes;
  final String source;
  final String lastVerified;
  final bool isSample;
}

class DataStatusSummary {
  const DataStatusSummary({
    required this.dataVersion,
    required this.tableCounts,
    required this.routesWithZeroStops,
    required this.placesLackingCoordinates,
    required this.oldestLastVerified,
    required this.hasSampleData,
  });

  final String? dataVersion;
  final Map<String, int> tableCounts;
  final int routesWithZeroStops;
  final int placesLackingCoordinates;
  final String? oldestLastVerified;
  final bool hasSampleData;
}

class SavedTripStop {
  const SavedTripStop({
    required this.id,
    required this.placeId,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.source,
    required this.lastVerified,
    required this.isSample,
    required this.modeValue,
    this.jeepneyRouteId,
    this.jeepneyRouteCode,
    this.jeepneyRouteName,
    required this.routeCoordinates,
    this.distanceKm,
    this.durationMinutes,
    this.isFallbackEstimate = false,
  });

  final String id;
  final String placeId;
  final String name;
  final String? category;
  final double latitude;
  final double longitude;
  final String source;
  final String lastVerified;
  final bool isSample;
  final String modeValue;
  final String? jeepneyRouteId;
  final String? jeepneyRouteCode;
  final String? jeepneyRouteName;
  final List<List<double>> routeCoordinates;
  final double? distanceKm;
  final double? durationMinutes;
  final bool isFallbackEstimate;

  Map<String, dynamic> toJson() => {
        'id': id,
        'place_id': placeId,
        'name': name,
        'category': category,
        'latitude': latitude,
        'longitude': longitude,
        'source': source,
        'last_verified': lastVerified,
        'is_sample': isSample,
        'mode': modeValue,
        'jeepney_route_id': jeepneyRouteId,
        'jeepney_route_code': jeepneyRouteCode,
        'jeepney_route_name': jeepneyRouteName,
        'route_coordinates': routeCoordinates,
        'distance_km': distanceKm,
        'duration_minutes': durationMinutes,
        'is_fallback_estimate': isFallbackEstimate,
      };

  factory SavedTripStop.fromJson(Map<String, dynamic> json) {
    final rawCoords = json['route_coordinates'];
    final coords = <List<double>>[];
    if (rawCoords is List) {
      for (final item in rawCoords) {
        if (item is List && item.length >= 2) {
          coords.add([
            (item[0] as num).toDouble(),
            (item[1] as num).toDouble(),
          ]);
        }
      }
    }
    return SavedTripStop(
      id: json['id'] as String? ?? '',
      placeId: json['place_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      category: json['category'] as String?,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      source: json['source'] as String? ?? 'Saved trip',
      lastVerified: json['last_verified'] as String? ?? '2026-01-01',
      isSample: json['is_sample'] == true,
      modeValue: json['mode'] as String? ?? 'walk',
      jeepneyRouteId: json['jeepney_route_id'] as String?,
      jeepneyRouteCode: json['jeepney_route_code'] as String?,
      jeepneyRouteName: json['jeepney_route_name'] as String?,
      routeCoordinates: coords,
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      durationMinutes: (json['duration_minutes'] as num?)?.toDouble(),
      isFallbackEstimate: json['is_fallback_estimate'] == true,
    );
  }
}

class SavedTrip {
  const SavedTrip({
    required this.id,
    required this.name,
    required this.originName,
    required this.originLatitude,
    required this.originLongitude,
    required this.stops,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String originName;
  final double originLatitude;
  final double originLongitude;
  final List<SavedTripStop> stops;
  final String createdAt;
  final String updatedAt;

  double get totalDistanceKm =>
      stops.fold<double>(0.0, (sum, s) => sum + (s.distanceKm ?? 0.0));

  double get totalDurationMinutes =>
      stops.fold<double>(0.0, (sum, s) => sum + (s.durationMinutes ?? 0.0));
}
