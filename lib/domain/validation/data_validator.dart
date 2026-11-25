import '../models/data_models.dart';

class ValidationIssue {
  const ValidationIssue({
    required this.file,
    required this.message,
    this.recordIndex,
    this.recordId,
  });

  final String file;
  final int? recordIndex;
  final String? recordId;
  final String message;

  @override
  String toString() {
    final location = StringBuffer('[$file]');
    if (recordIndex != null) {
      location.write(' record #${recordIndex! + 1}');
    }
    if (recordId != null && recordId!.isNotEmpty) {
      location.write(' (id: $recordId)');
    }
    return '$location: $message';
  }
}

class ValidationResult {
  const ValidationResult(this.issues);

  final List<ValidationIssue> issues;

  bool get isValid => issues.isEmpty;
}

class DataValidator {
  static const List<String> requiredFiles = [
    'meta.json',
    'places.json',
    'jeepney_routes.json',
    'route_stops.json',
    'tricycle_zones.json',
    'tricycle_zone_places.json',
    'fare_rules.json',
    'fixed_fares.json',
    'fare_history.json',
    'travel_time_rules.json',
  ];

  static final RegExp _isoDatePattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(T(\d{2}):(\d{2}):(\d{2})(\.\d+)?(Z|[+-]\d{2}:\d{2})?)?$',
  );

  static bool isValidIsoDate(String value) {
    final match = _isoDatePattern.firstMatch(value);
    if (match == null) return false;

    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return false;

    final parsed = DateTime.tryParse(value);
    if (parsed == null) return false;

    final checkDate = DateTime.utc(year, month, day);
    return checkDate.year == year &&
        checkDate.month == month &&
        checkDate.day == day;
  }

  static ValidationResult validateDataset(
    Map<String, dynamic> files, {
    bool isRelease = false,
  }) {
    final issues = <ValidationIssue>[];

    for (final file in requiredFiles) {
      if (!files.containsKey(file)) {
        issues.add(
          ValidationIssue(file: file, message: 'missing required data file'),
        );
      }
    }

    final boundingBox = _validateMeta(
      files['meta.json'],
      issues,
      isRelease: isRelease,
    );

    final placeIds = _validatePlaces(
      files['places.json'],
      boundingBox,
      issues,
      isRelease: isRelease,
    );

    final routeIds = _validateJeepneyRoutes(
      files['jeepney_routes.json'],
      issues,
      isRelease: isRelease,
    );

    _validateRouteStops(
      files['route_stops.json'],
      routeIds,
      boundingBox,
      issues,
      isRelease: isRelease,
    );

    final zoneIds = _validateTricycleZones(
      files['tricycle_zones.json'],
      issues,
      isRelease: isRelease,
    );

    _validateTricycleZonePlaces(
      files['tricycle_zone_places.json'],
      zoneIds,
      placeIds,
      issues,
      isRelease: isRelease,
    );

    _validateFareRules(
      files['fare_rules.json'],
      issues,
      isRelease: isRelease,
    );

    _validateFixedFares(
      files['fixed_fares.json'],
      placeIds,
      issues,
      isRelease: isRelease,
    );

    _validateFareHistory(
      files['fare_history.json'],
      issues,
      isRelease: isRelease,
    );

    _validateTravelTimeRules(
      files['travel_time_rules.json'],
      issues,
      isRelease: isRelease,
    );

    return ValidationResult(issues);
  }

  static BoundingBox? _validateMeta(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'meta.json';
    if (raw == null) return null;
    if (raw is! Map<String, dynamic>) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'must be a JSON object',
        ),
      );
      return null;
    }

    final version = raw['data_version'];
    if (version == null || version.toString().trim().isEmpty) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing required field "data_version"',
        ),
      );
    }

    if (isRelease && raw['is_sample'] == true) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'sample data ("is_sample": true) is not allowed in release builds',
        ),
      );
    }

    final lastVerified = raw['last_verified'];
    if (lastVerified != null) {
      if (lastVerified is! String || !isValidIsoDate(lastVerified)) {
        issues.add(
          ValidationIssue(
            file: file,
            message: 'field "last_verified" must be ISO date format (got "$lastVerified")',
          ),
        );
      }
    }

    final bboxRaw = raw['bounding_box'];
    if (bboxRaw is! Map<String, dynamic>) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing required object "bounding_box"',
        ),
      );
      return null;
    }

    final minLat = _asDouble(bboxRaw['min_lat']);
    final maxLat = _asDouble(bboxRaw['max_lat']);
    final minLng = _asDouble(bboxRaw['min_lng']);
    final maxLng = _asDouble(bboxRaw['max_lng']);

    if (minLat == null) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing or non-numeric "bounding_box.min_lat"',
        ),
      );
    }
    if (maxLat == null) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing or non-numeric "bounding_box.max_lat"',
        ),
      );
    }
    if (minLng == null) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing or non-numeric "bounding_box.min_lng"',
        ),
      );
    }
    if (maxLng == null) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'missing or non-numeric "bounding_box.max_lng"',
        ),
      );
    }

    if (minLat == null || maxLat == null || minLng == null || maxLng == null) {
      return null;
    }

    if (minLat >= maxLat || minLng >= maxLng) {
      issues.add(
        const ValidationIssue(
          file: file,
          message: 'bounding_box must have min_lat < max_lat and min_lng < max_lng',
        ),
      );
      return null;
    }

    return BoundingBox(
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
    );
  }

  static Set<String> _validatePlaces(
    dynamic raw,
    BoundingBox? boundingBox,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'places.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return ids;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);
      _requireString(record, 'name', file, i, id, issues);
      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
      _validateCoordinates(record, boundingBox, file, i, id, issues);
    }
    return ids;
  }

  static Set<String> _validateJeepneyRoutes(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'jeepney_routes.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return ids;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);
      _requireString(record, 'code', file, i, id, issues);
      _requireString(record, 'name', file, i, id, issues);
      _requireString(record, 'origin', file, i, id, issues);
      _requireString(record, 'destination', file, i, id, issues);
      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
    return ids;
  }

  static void _validateRouteStops(
    dynamic raw,
    Set<String> routeIds,
    BoundingBox? boundingBox,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'route_stops.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final routeId = _requireString(record, 'route_id', file, i, id, issues);
      if (routeId != null && !routeIds.contains(routeId)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'unresolved foreign key "route_id": "$routeId" not found in jeepney_routes.json',
          ),
        );
      }

      final stopOrder = record['stop_order'];
      if (stopOrder is! int || stopOrder < 1) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "stop_order" must be an integer >= 1',
          ),
        );
      }

      _requireString(record, 'stop_name', file, i, id, issues);
      _validateOptionalIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
      _validateCoordinates(record, boundingBox, file, i, id, issues);
    }
  }

  static Set<String> _validateTricycleZones(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'tricycle_zones.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return ids;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);
      _requireString(record, 'name', file, i, id, issues);
      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
    return ids;
  }

  static void _validateTricycleZonePlaces(
    dynamic raw,
    Set<String> zoneIds,
    Set<String> placeIds,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'tricycle_zone_places.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final zoneId = _requireString(record, 'zone_id', file, i, id, issues);
      if (zoneId != null && !zoneIds.contains(zoneId)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'unresolved foreign key "zone_id": "$zoneId" not found in tricycle_zones.json',
          ),
        );
      }

      final placeId = _requireString(record, 'place_id', file, i, id, issues);
      if (placeId != null && !placeIds.contains(placeId)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'unresolved foreign key "place_id": "$placeId" not found in places.json',
          ),
        );
      }

      _validateOptionalIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
  }

  static void _validateFareRules(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'fare_rules.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final modeRaw = _requireString(record, 'mode', file, i, id, issues);
      if (modeRaw != null && TransportMode.tryParse(modeRaw) == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'invalid "mode": "$modeRaw" (must be "jeepney" or "tricycle")',
          ),
        );
      }

      final fareTypeRaw =
          _requireString(record, 'fare_type', file, i, id, issues);
      final fareType = FareType.tryParse(fareTypeRaw);
      if (fareTypeRaw != null && fareType == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'invalid "fare_type": "$fareTypeRaw" (must be "distance_based" or "flat")',
          ),
        );
      }

      final baseFare = _asDouble(record['base_fare']);
      if (baseFare == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'missing or non-numeric required field "base_fare"',
          ),
        );
      } else if (baseFare < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "base_fare" cannot be negative ($baseFare)',
          ),
        );
      }

      final baseDistance = _asDouble(record['base_distance_km']);
      if (record['base_distance_km'] != null && baseDistance == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "base_distance_km" must be numeric or null',
          ),
        );
      } else if (baseDistance != null && baseDistance < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "base_distance_km" cannot be negative ($baseDistance)',
          ),
        );
      }

      final perAdditional = _asDouble(record['per_additional_km']);
      if (record['per_additional_km'] != null && perAdditional == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "per_additional_km" must be numeric or null',
          ),
        );
      } else if (perAdditional != null && perAdditional < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "per_additional_km" cannot be negative ($perAdditional)',
          ),
        );
      }

      final maxBaseFare = _asDouble(record['max_base_fare']);
      if (record['max_base_fare'] != null && maxBaseFare == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "max_base_fare" must be numeric or null',
          ),
        );
      } else if (maxBaseFare != null && maxBaseFare < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "max_base_fare" cannot be negative ($maxBaseFare)',
          ),
        );
      }

      final maxPerAdditional = _asDouble(record['max_per_additional_km']);
      if (record['max_per_additional_km'] != null &&
          maxPerAdditional == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "max_per_additional_km" must be numeric or null',
          ),
        );
      } else if (maxPerAdditional != null && maxPerAdditional < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message:
                'field "max_per_additional_km" cannot be negative ($maxPerAdditional)',
          ),
        );
      }

      if (fareType == FareType.distanceBased) {
        if (baseDistance == null) {
          issues.add(
            ValidationIssue(
              file: file,
              recordIndex: i,
              recordId: id,
              message: 'distance_based fare rule requires "base_distance_km"',
            ),
          );
        }
        if (perAdditional == null) {
          issues.add(
            ValidationIssue(
              file: file,
              recordIndex: i,
              recordId: id,
              message: 'distance_based fare rule requires "per_additional_km"',
            ),
          );
        }
      }

      final discountPct = _asDouble(record['discount_pct']);
      if (record['discount_pct'] != null && discountPct == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "discount_pct" must be numeric or null',
          ),
        );
      } else if (discountPct != null && (discountPct < 0 || discountPct > 100)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "discount_pct" must be between 0 and 100 ($discountPct)',
          ),
        );
      }

      _requireIsoDate(record, 'effective_date', file, i, id, issues);
      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
  }

  static void _validateFixedFares(
    dynamic raw,
    Set<String> placeIds,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'fixed_fares.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final modeRaw = _requireString(record, 'mode', file, i, id, issues);
      if (modeRaw != null && TransportMode.tryParse(modeRaw) == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'invalid "mode": "$modeRaw" (must be "jeepney" or "tricycle")',
          ),
        );
      }

      final originId =
          _requireString(record, 'origin_place_id', file, i, id, issues);
      if (originId != null && !placeIds.contains(originId)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'unresolved foreign key "origin_place_id": "$originId" not found in places.json',
          ),
        );
      }

      final destId =
          _requireString(record, 'destination_place_id', file, i, id, issues);
      if (destId != null && !placeIds.contains(destId)) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'unresolved foreign key "destination_place_id": "$destId" not found in places.json',
          ),
        );
      }

      final fare = _asDouble(record['fare']);
      if (fare == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'missing or non-numeric required field "fare"',
          ),
        );
      } else if (fare < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "fare" cannot be negative ($fare)',
          ),
        );
      }

      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
  }

  static void _validateFareHistory(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'fare_history.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final modeRaw = _requireString(record, 'mode', file, i, id, issues);
      if (modeRaw != null && TransportMode.tryParse(modeRaw) == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'invalid "mode": "$modeRaw" (must be "jeepney" or "tricycle")',
          ),
        );
      }

      final oldFare = _asDouble(record['old_fare']);
      if (record['old_fare'] != null && oldFare == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "old_fare" must be numeric or null',
          ),
        );
      } else if (oldFare != null && oldFare < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "old_fare" cannot be negative ($oldFare)',
          ),
        );
      }

      final newFare = _asDouble(record['new_fare']);
      if (record['new_fare'] != null && newFare == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "new_fare" must be numeric or null',
          ),
        );
      } else if (newFare != null && newFare < 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "new_fare" cannot be negative ($newFare)',
          ),
        );
      }

      _requireIsoDate(record, 'effective_date', file, i, id, issues);
      _requireString(record, 'announcement_text', file, i, id, issues);
      _requireString(record, 'source', file, i, id, issues);
      _validateOptionalIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
  }

  static void _validateTravelTimeRules(
    dynamic raw,
    List<ValidationIssue> issues, {
    required bool isRelease,
  }) {
    const file = 'travel_time_rules.json';
    final ids = <String>{};
    final list = _expectList(raw, file, issues);
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      final record = _expectRecord(list[i], file, i, issues);
      if (record == null) continue;

      final id = _requireString(record, 'id', file, i, null, issues);
      _trackUniqueId(id, ids, file, i, issues);

      final modeRaw = _requireString(record, 'mode', file, i, id, issues);
      if (modeRaw != null && TransportMode.tryParse(modeRaw) == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'invalid "mode": "$modeRaw" (must be "jeepney" or "tricycle")',
          ),
        );
      }

      final speed = _asDouble(record['avg_speed_kmh']);
      if (speed == null) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'missing or non-numeric required field "avg_speed_kmh"',
          ),
        );
      } else if (speed <= 0) {
        issues.add(
          ValidationIssue(
            file: file,
            recordIndex: i,
            recordId: id,
            message: 'field "avg_speed_kmh" must be greater than 0 ($speed)',
          ),
        );
      }

      _requireString(record, 'source', file, i, id, issues);
      _requireIsoDate(record, 'last_verified', file, i, id, issues);
      _checkReleaseSample(record, file, i, id, isRelease, issues);
    }
  }

  static List<dynamic>? _expectList(
    dynamic raw,
    String file,
    List<ValidationIssue> issues,
  ) {
    if (raw == null) return null;
    if (raw is! List<dynamic>) {
      issues.add(ValidationIssue(file: file, message: 'must be a JSON array'));
      return null;
    }
    return raw;
  }

  static Map<String, dynamic>? _expectRecord(
    dynamic item,
    String file,
    int index,
    List<ValidationIssue> issues,
  ) {
    if (item is! Map<String, dynamic>) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          message: 'record must be a JSON object',
        ),
      );
      return null;
    }
    return item;
  }

  static String? _requireString(
    Map<String, dynamic> record,
    String key,
    String file,
    int index,
    String? recordId,
    List<ValidationIssue> issues,
  ) {
    final value = record[key];
    if (value is! String || value.trim().isEmpty) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'missing required field "$key"',
        ),
      );
      return null;
    }
    return value;
  }

  static void _requireIsoDate(
    Map<String, dynamic> record,
    String key,
    String file,
    int index,
    String? recordId,
    List<ValidationIssue> issues,
  ) {
    final value = record[key];
    if (value is! String || value.trim().isEmpty) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'missing required field "$key"',
        ),
      );
      return;
    }
    if (!isValidIsoDate(value)) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'field "$key" is not valid ISO date format (got "$value")',
        ),
      );
    }
  }

  static void _validateOptionalIsoDate(
    Map<String, dynamic> record,
    String key,
    String file,
    int index,
    String? recordId,
    List<ValidationIssue> issues,
  ) {
    final value = record[key];
    if (value == null) return;
    if (value is! String || !isValidIsoDate(value)) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'field "$key" is not valid ISO date format (got "$value")',
        ),
      );
    }
  }

  static void _trackUniqueId(
    String? id,
    Set<String> seen,
    String file,
    int index,
    List<ValidationIssue> issues,
  ) {
    if (id == null) return;
    if (!seen.add(id)) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: id,
          message: 'duplicate id "$id"',
        ),
      );
    }
  }

  static void _checkReleaseSample(
    Map<String, dynamic> record,
    String file,
    int index,
    String? recordId,
    bool isRelease,
    List<ValidationIssue> issues,
  ) {
    final isSample = record['is_sample'];
    if (isSample != null && isSample is! bool) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'field "is_sample" must be a boolean if provided',
        ),
      );
      return;
    }
    if (isRelease && isSample == true) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'sample record ("is_sample": true) is not allowed in release builds',
        ),
      );
    }
  }

  static void _validateCoordinates(
    Map<String, dynamic> record,
    BoundingBox? boundingBox,
    String file,
    int index,
    String? recordId,
    List<ValidationIssue> issues,
  ) {
    final rawLat = record['latitude'];
    final rawLng = record['longitude'];
    if (rawLat == null && rawLng == null) return;

    final lat = _asDouble(rawLat);
    final lng = _asDouble(rawLng);

    if (lat == null || lng == null) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message: 'both "latitude" and "longitude" must be numeric when either is provided',
        ),
      );
      return;
    }

    if (boundingBox != null && !boundingBox.contains(lat, lng)) {
      issues.add(
        ValidationIssue(
          file: file,
          recordIndex: index,
          recordId: recordId,
          message:
              'coordinate ($lat, $lng) is outside meta.json bounding box '
              '[lat: ${boundingBox.minLat}..${boundingBox.maxLat}, '
              'lng: ${boundingBox.minLng}..${boundingBox.maxLng}]',
        ),
      );
    }
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return null;
  }
}
