enum TransportMode {
  jeepney('jeepney', 'Jeepney'),
  tricycle('tricycle', 'Tricycle');

  const TransportMode(this.value, this.label);

  final String value;
  final String label;

  static TransportMode? tryParse(String? raw) {
    if (raw == null) return null;
    for (final mode in TransportMode.values) {
      if (mode.value == raw) return mode;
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

enum PassengerType {
  regular('Regular'),
  discounted('Discounted');

  const PassengerType(this.label);

  final String label;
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
