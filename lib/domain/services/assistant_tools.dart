import 'dart:async';

import 'package:latlong2/latlong.dart';

import '../models/data_models.dart';
import '../repositories/transit_repository.dart';
import 'distance_service.dart';
import 'trip_planner_service.dart';

enum AssistantToolName {
  getUserLocation('get_user_location'),
  searchPlace('search_place'),
  planTrip('plan_trip'),
  loadTripOnMap('load_trip_on_map');

  const AssistantToolName(this.wireName);

  final String wireName;

  static AssistantToolName? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim();
    for (final name in AssistantToolName.values) {
      if (name.wireName == normalized) return name;
    }
    return null;
  }
}

class AssistantToolDefinition {
  const AssistantToolDefinition({
    required this.name,
    required this.description,
    required this.parametersSchema,
  });

  final AssistantToolName name;
  final String description;
  final Map<String, dynamic> parametersSchema;

  Map<String, dynamic> toGeminiFunctionDeclaration() {
    return {
      'name': name.wireName,
      'description': description,
      'parameters': parametersSchema,
    };
  }
}

class AssistantToolCall {
  const AssistantToolCall({required this.name, this.arguments = const {}});

  final String name;
  final Map<String, dynamic> arguments;
}

class AssistantToolResult {
  const AssistantToolResult({
    required this.toolName,
    required this.success,
    required this.data,
    this.citations = const [],
    this.errorMessage,
  });

  final String toolName;
  final bool success;
  final Map<String, dynamic> data;
  final List<String> citations;
  final String? errorMessage;

  Map<String, dynamic> toJson() {
    return {
      'tool_name': toolName,
      'success': success,
      'data': data,
      'citations': citations,
      if (errorMessage != null) 'error_message': errorMessage,
    };
  }
}

class AssistantPlaceMatch {
  const AssistantPlaceMatch({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.source,
    required this.lastVerified,
    required this.isSample,
    this.category,
  });

  final String id;
  final String name;
  final String? category;
  final double latitude;
  final double longitude;
  final String source;
  final String lastVerified;
  final bool isSample;

  factory AssistantPlaceMatch.fromPlace(Place place) {
    return AssistantPlaceMatch(
      id: place.id,
      name: place.name,
      category: place.category,
      latitude: place.latitude!,
      longitude: place.longitude!,
      source: place.source,
      lastVerified: place.lastVerified,
      isSample: place.isSample,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      if (category != null) 'category': category,
      'latitude': latitude,
      'longitude': longitude,
      'source': source,
      'last_verified': lastVerified,
      'is_sample': isSample,
    };
  }
}

typedef TripMapLoader = FutureOr<void> Function(TripPlanOption option);
typedef PassengerTypeReader = PassengerType Function();
typedef CommutePreferencesReader = CommutePreferences Function();
typedef UserCoordinateReader = LatLng? Function();
typedef UserLocationFetcher = Future<LatLng?> Function();

/// Defines and executes the four AI assistant tools:
/// 1. `get_user_location`
/// 2. `search_place`
/// 3. `plan_trip`
/// 4. `load_trip_on_map`
class AssistantToolbox {
  AssistantToolbox({
    required this.repository,
    required this.geocodingService,
    required this.tripPlannerService,
    this.onLoadTripOnMap,
    this.readPassengerType,
    this.readCommutePreferences,
    this.readUserCoordinate,
    this.fetchUserLocation,
  });

  final TransitRepository repository;
  final GeocodingService geocodingService;
  final TripPlannerService tripPlannerService;
  final TripMapLoader? onLoadTripOnMap;
  final PassengerTypeReader? readPassengerType;
  final CommutePreferencesReader? readCommutePreferences;
  final UserCoordinateReader? readUserCoordinate;
  final UserLocationFetcher? fetchUserLocation;

  final Map<String, TripPlanOption> _plannedOptionsById = {};

  TripPlanOption? getCachedOption(String optionId) =>
      _plannedOptionsById[optionId.trim()];

  static const List<AssistantToolDefinition> toolDefinitions = [
    AssistantToolDefinition(
      name: AssistantToolName.getUserLocation,
      description:
          'Gets the user current GPS latitude and longitude coordinates. '
          'Call this first whenever the user asks to go, route, commute, or navigate '
          'to a destination without naming a starting point.',
      parametersSchema: {'type': 'object', 'properties': <String, dynamic>{}},
    ),
    AssistantToolDefinition(
      name: AssistantToolName.searchPlace,
      description:
          'Searches local transit places and geocoding results to resolve a place name '
          '(such as "SM Mall" or "Paranaque city hall") into map coordinates.',
      parametersSchema: {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description': 'The place name or landmark to search for.',
          },
          'focus_lat': {
            'type': 'number',
            'description':
                'Optional latitude to bias nearby geocoding results.',
          },
          'focus_lng': {
            'type': 'number',
            'description':
                'Optional longitude to bias nearby geocoding results.',
          },
          'limit': {
            'type': 'integer',
            'description':
                'Maximum number of coordinate matches to return (default 5).',
          },
        },
        'required': ['query'],
      },
    ),
    AssistantToolDefinition(
      name: AssistantToolName.planTrip,
      description:
          'Calls the SakaySaan routing engine between origin and destination coordinates '
          'and returns up to 5 ranked trip options (prioritizing preferred vehicle modes) '
          'with legs, fares, duration, distance, and citations.',
      parametersSchema: {
        'type': 'object',
        'properties': {
          'origin_lat': {'type': 'number', 'description': 'Origin latitude.'},
          'origin_lng': {'type': 'number', 'description': 'Origin longitude.'},
          'origin_name': {
            'type': 'string',
            'description': 'Optional origin label.',
          },
          'destination_lat': {
            'type': 'number',
            'description': 'Destination latitude.',
          },
          'destination_lng': {
            'type': 'number',
            'description': 'Destination longitude.',
          },
          'destination_name': {
            'type': 'string',
            'description': 'Optional destination label.',
          },
          'preference': {
            'type': 'string',
            'enum': ['cheapest', 'fastest', 'balanced'],
            'description': 'Routing preference.',
          },
          'max_walking_km': {
            'type': 'number',
            'description': 'Maximum total walking distance in km.',
          },
          'max_transfers': {
            'type': 'integer',
            'description': 'Maximum number of ride transfers.',
          },
          'max_budget_php': {
            'type': 'number',
            'description': 'Optional maximum total fare budget in PHP.',
          },
        },
        'required': [
          'origin_lat',
          'origin_lng',
          'destination_lat',
          'destination_lng',
        ],
      },
    ),
    AssistantToolDefinition(
      name: AssistantToolName.loadTripOnMap,
      description:
          'Loads a chosen planned trip option into the Explore map trip builder so the user '
          'can edit stops, save the route as a bookmark, or start navigation.',
      parametersSchema: {
        'type': 'object',
        'properties': {
          'option_id': {
            'type': 'string',
            'description': 'The option_id returned by plan_trip.',
          },
          'option': {
            'type': 'object',
            'description': 'Optional full trip option payload when option_id is not cached.',
          },
        },
      },
    ),
  ];

  static List<Map<String, dynamic>> get geminiFunctionDeclarations => [
    for (final def in toolDefinitions) def.toGeminiFunctionDeclaration(),
  ];

  Future<AssistantToolResult> execute(AssistantToolCall call) async {
    final parsedName = AssistantToolName.tryParse(call.name);
    if (parsedName == null) {
      return AssistantToolResult(
        toolName: call.name,
        success: false,
        data: const {},
        errorMessage: 'Unknown assistant tool: ${call.name}',
      );
    }

    switch (parsedName) {
      case AssistantToolName.getUserLocation:
        return getUserLocation();

      case AssistantToolName.searchPlace:
        final query = call.arguments['query']?.toString() ?? '';
        final focusLat = _readDouble(call.arguments['focus_lat']);
        final focusLng = _readDouble(call.arguments['focus_lng']);
        final limit = _readInt(call.arguments['limit']) ?? 5;
        return searchPlace(
          query: query,
          focusPoint: (focusLat != null && focusLng != null)
              ? LatLng(focusLat, focusLng)
              : null,
          limit: limit,
        );

      case AssistantToolName.planTrip:
        final originLat = _readDouble(call.arguments['origin_lat']);
        final originLng = _readDouble(call.arguments['origin_lng']);
        final destLat = _readDouble(call.arguments['destination_lat']);
        final destLng = _readDouble(call.arguments['destination_lng']);
        if (originLat == null ||
            originLng == null ||
            destLat == null ||
            destLng == null) {
          return const AssistantToolResult(
            toolName: 'plan_trip',
            success: false,
            data: {},
            errorMessage: 'origin_lat, origin_lng, destination_lat, and destination_lng are required.',
          );
        }
        final rawPref = call.arguments['preference']?.toString();
        return planTrip(
          origin: LatLng(originLat, originLng),
          originName: call.arguments['origin_name']?.toString() ?? 'Origin',
          destination: LatLng(destLat, destLng),
          destinationName:
              call.arguments['destination_name']?.toString() ?? 'Destination',
          preference: rawPref != null ? TripPreference.tryParse(rawPref) : null,
          maxWalkingKm: _readDouble(call.arguments['max_walking_km']),
          maxTransfers: _readInt(call.arguments['max_transfers']) ?? 2,
          maxBudgetPhp: _readDouble(call.arguments['max_budget_php']),
        );

      case AssistantToolName.loadTripOnMap:
        final optionId = call.arguments['option_id']?.toString();
        final rawOption = call.arguments['option'];
        return loadTripOnMap(
          optionId: optionId,
          optionJson: rawOption is Map<String, dynamic> ? rawOption : null,
        );
    }
  }

  /// Tool 0: Gets the user's current GPS coordinates.
  Future<AssistantToolResult> getUserLocation() async {
    LatLng? coord;
    try {
      coord = await fetchUserLocation?.call();
    } catch (_) {
      coord = null;
    }
    coord ??= readUserCoordinate?.call();

    if (coord == null) {
      return const AssistantToolResult(
        toolName: 'get_user_location',
        success: false,
        data: {'available': false},
        errorMessage:
            'User GPS location is unavailable or location permission is denied. '
            'Ask the user where they are starting from.',
      );
    }

    return AssistantToolResult(
      toolName: 'get_user_location',
      success: true,
      data: {
        'available': true,
        'latitude': coord.latitude,
        'longitude': coord.longitude,
        'source': 'Device GPS',
      },
      citations: const ['User GPS location'],
    );
  }

  /// Tool 1: Turns a place name the user typed into coordinates.
  Future<AssistantToolResult> searchPlace({
    required String query,
    LatLng? focusPoint,
    int limit = 5,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const AssistantToolResult(
        toolName: 'search_place',
        success: false,
        data: {'query': '', 'matches': []},
        errorMessage: 'Search query cannot be empty.',
      );
    }

    final normalizedQuery = trimmed.toLowerCase();
    final tokens = normalizedQuery
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final uniqueTokens = tokens.toSet().toList();
    final bigrams = <String>[
      for (var i = 0; i < tokens.length - 1; i++)
        '${tokens[i]} ${tokens[i + 1]}',
    ];

    final localPlaces = await repository.getPlaces();
    final scoredLocal = <({Place place, int score})>[];
    for (final place in localPlaces) {
      if (!place.hasCoordinates) continue;
      final nameLower = place.name.toLowerCase();
      final catLower = (place.category ?? '').toLowerCase();
      var score = 0;
      if (nameLower == normalizedQuery) {
        score = 100;
      } else if (nameLower.startsWith(normalizedQuery)) {
        score = 80;
      } else if (nameLower.contains(normalizedQuery)) {
        score = 65;
      } else if (uniqueTokens.length > 1 &&
          uniqueTokens.every(
            (t) => nameLower.contains(t) || catLower.contains(t),
          )) {
        score = 50;
      } else if (bigrams.any((bg) => nameLower.contains(bg))) {
        score = 45;
      } else if (catLower.contains(normalizedQuery)) {
        score = 35;
      } else if (uniqueTokens.length >= 2 &&
          uniqueTokens.where((t) => nameLower.contains(t)).length >= 2) {
        score = 25;
      }
      if (score > 0) {
        scoredLocal.add((place: place, score: score));
      }
    }
    scoredLocal.sort((a, b) => b.score.compareTo(a.score));

    final remoteResult = await geocodingService.searchPlaces(
      query: trimmed,
      focusPoint: focusPoint ?? readUserCoordinate?.call(),
    );

    final matches = <AssistantPlaceMatch>[];
    final seenIds = <String>{};

    void addIfUnique(Place place) {
      if (!place.hasCoordinates || seenIds.contains(place.id)) return;
      final duplicateCoord = matches.any(
        (m) =>
            HaversineDistanceService.computeHaversineKm(
                  m.latitude,
                  m.longitude,
                  place.latitude!,
                  place.longitude!,
                ) <
                0.03 &&
            m.name.toLowerCase() == place.name.toLowerCase(),
      );
      if (duplicateCoord) return;
      seenIds.add(place.id);
      matches.add(AssistantPlaceMatch.fromPlace(place));
    }

    for (final entry in scoredLocal) {
      addIfUnique(entry.place);
    }
    for (final place in remoteResult.places) {
      addIfUnique(place);
    }

    final capped = limit > 0 ? matches.take(limit).toList() : matches;
    final citations = <String>{
      for (final m in capped) '${m.name} (${m.source})',
    }.toList();

    return AssistantToolResult(
      toolName: 'search_place',
      success: capped.isNotEmpty,
      data: {
        'query': trimmed,
        'matches': [for (final m in capped) m.toJson()],
        if (remoteResult.statusMessage != null)
          'status_message': remoteResult.statusMessage,
      },
      citations: citations,
      errorMessage: capped.isEmpty
          ? (remoteResult.statusMessage ??
                'No places with coordinates found for "$trimmed".')
          : null,
    );
  }

  /// Tool 2: Calls the routing engine and returns structured trip options,
  /// applying saved user personalization (budget, preferred modes, money/speed ratio).
  Future<AssistantToolResult> planTrip({
    required LatLng origin,
    required LatLng destination,
    String originName = 'Origin',
    String destinationName = 'Destination',
    TripPreference? preference,
    PassengerType? passengerType,
    double? maxWalkingKm,
    int maxTransfers = 2,
    double? maxBudgetPhp,
  }) async {
    final prefs = readCommutePreferences?.call();
    final resolvedPassenger =
        passengerType ?? readPassengerType?.call() ?? PassengerType.regular;
    final ratio = prefs?.moneyVsSpeedRatio ?? 0.5;
    final resolvedPreference =
        preference ??
        (ratio <= 0.33
            ? TripPreference.cheapest
            : (ratio >= 0.67
                  ? TripPreference.fastest
                  : TripPreference.balanced));
    final resolvedBudget = maxBudgetPhp ?? prefs?.maxBudgetPhp;
    final resolvedModes = prefs?.preferredModes ?? const <TransportMode>{};
    final resolvedMaxWalkingKm = maxWalkingKm ?? prefs?.maxWalkingKm ?? 1.2;

    final result = await tripPlannerService.planTrip(
      TripPlanRequest(
        origin: origin,
        destination: destination,
        originName: originName,
        destinationName: destinationName,
        preference: resolvedPreference,
        passengerType: resolvedPassenger,
        maxWalkingKm: resolvedMaxWalkingKm,
        maxTransfers: maxTransfers,
        maxBudgetPhp: resolvedBudget,
        preferredModes: resolvedModes,
        moneyVsSpeedRatio: ratio,
      ),
    );

    final cappedOptions = result.options.take(5).toList();
    for (final option in cappedOptions) {
      _plannedOptionsById[option.optionId] = option;
    }
    final cappedResult = cappedOptions.length == result.options.length
        ? result
        : TripPlanResult(
            options: cappedOptions,
            citations: <String>{
              for (final opt in cappedOptions) ...opt.citations,
            }.toList(),
            failureReason: result.failureReason,
            suggestedRelaxation: result.suggestedRelaxation,
          );

    return AssistantToolResult(
      toolName: 'plan_trip',
      success: cappedResult.hasOptions,
      data: {
        'origin_name': originName,
        'destination_name': destinationName,
        'passenger_type': resolvedPassenger.label,
        'applied_budget_php': ?resolvedBudget,
        'applied_max_walking_km': resolvedMaxWalkingKm,
        if (resolvedModes.isNotEmpty)
          'preferred_modes': [for (final m in resolvedModes) m.label],
        'money_vs_speed_ratio': ratio,
        ...cappedResult.toJson(includePolylines: false),
      },
      citations: cappedResult.citations,
      errorMessage: cappedResult.hasOptions ? null : cappedResult.failureReason,
    );
  }

  /// Tool 3: Loads a chosen trip option into the Explore map trip builder.
  Future<AssistantToolResult> loadTripOnMap({
    String? optionId,
    Map<String, dynamic>? optionJson,
    TripPlanOption? option,
  }) async {
    TripPlanOption? resolved = option;
    if (resolved == null && optionId != null && optionId.trim().isNotEmpty) {
      resolved = _plannedOptionsById[optionId.trim()];
    }
    if (resolved == null && optionJson != null) {
      resolved = TripPlanOption.fromJson(optionJson);
    }

    if (resolved == null) {
      return const AssistantToolResult(
        toolName: 'load_trip_on_map',
        success: false,
        data: {},
        errorMessage: 'No matching trip option found. Pass a valid option_id from plan_trip or full option object.',
      );
    }

    if (resolved.legs.isEmpty) {
      return const AssistantToolResult(
        toolName: 'load_trip_on_map',
        success: false,
        data: {},
        errorMessage: 'Cannot load an option with no legs onto the map.',
      );
    }

    final loader = onLoadTripOnMap;
    if (loader == null) {
      return const AssistantToolResult(
        toolName: 'load_trip_on_map',
        success: false,
        data: {},
        errorMessage: 'Map trip builder loader is not attached.',
      );
    }

    await loader(resolved);

    return AssistantToolResult(
      toolName: 'load_trip_on_map',
      success: true,
      data: {
        'loaded': true,
        'option_id': resolved.optionId,
        'label': resolved.label,
        'origin_name': resolved.originName,
        'destination_name': resolved.destinationName,
        'leg_count': resolved.legs.length,
        'total_fare_php': resolved.totalFarePhp,
        'total_distance_km': resolved.totalDistanceKm,
        'total_duration_minutes': resolved.totalDurationMinutes,
      },
      citations: resolved.citations,
    );
  }

  static double? _readDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static int? _readInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }
}
