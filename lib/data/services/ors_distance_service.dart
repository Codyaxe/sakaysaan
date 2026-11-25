import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../domain/models/data_models.dart';
import '../../domain/services/distance_service.dart';
import 'distance_cache_store.dart';

class OrsDistanceService
    implements DistanceService, RoadRouteService, GeocodingService {
  OrsDistanceService({
    required this.cacheStore,
    http.Client? httpClient,
    String? apiKey,
    this.requestTimeout = const Duration(seconds: 15),
    this.fallback = const HaversineDistanceService(),
  }) : _httpClient = httpClient ?? http.Client(),
       _apiKey = apiKey ?? const String.fromEnvironment('ORS_API_KEY');

  static const String _directionsEndpoint =
      'https://api.heigit.org/openrouteservice/v2/directions/driving-car';
  static const String _baseDirectionsUrl =
      'https://api.heigit.org/openrouteservice/v2/directions';

  final DistanceCacheStore cacheStore;
  final http.Client _httpClient;
  final String _apiKey;
  final Duration requestTimeout;
  final HaversineDistanceService fallback;
  final Map<String, RoadRouteResult> _roadRouteCache = {};
  DateTime? _rateLimitedUntil;

  @override
  Future<DistanceResult?> getDistance(Place origin, Place destination) async {
    if (!origin.hasCoordinates || !destination.hasCoordinates) {
      return null;
    }

    if (origin.id == destination.id) {
      return const DistanceResult(
        distanceKm: 0.0,
        label: 'OpenRouteService driving distance',
        isStraightLineEstimate: false,
      );
    }

    // 1. Check SQLite cache before calling the API.
    final cached = await cacheStore.get(origin.id, destination.id);
    if (cached != null) {
      return DistanceResult(
        distanceKm: cached.distanceKm,
        label: 'driving distance (cached)',
        isStraightLineEstimate: false,
      );
    }

    // 2. If no API key is configured via --dart-define=ORS_API_KEY, fall back.
    final trimmedKey = _apiKey.trim();
    if (trimmedKey.isEmpty) {
      return await fallback.getDistance(origin, destination);
    }

    // 3. Query OpenRouteService Directions API (driving-car profile).
    try {
      final response = await _httpClient
          .post(
            Uri.parse(_directionsEndpoint),
            headers: {
              'Authorization': trimmedKey,
              'Content-Type': 'application/json',
              'Accept': 'application/json, application/geo+json',
            },
            body: jsonEncode({
              'coordinates': [
                [origin.longitude!, origin.latitude!],
                [destination.longitude!, destination.latitude!],
              ],
              'radiuses': [-1, -1],
            }),
          )
          .timeout(requestTimeout);

      // Handle HTTP 429 rate limits and any non-200 failure via fallback.
      if (response.statusCode == 429 || response.statusCode != 200) {
        return await fallback.getDistance(origin, destination);
      }

      final distanceMeters = _extractDistanceMeters(response.body);
      if (distanceMeters == null || distanceMeters < 0) {
        return await fallback.getDistance(origin, destination);
      }

      final distanceKm = distanceMeters / 1000.0;
      await cacheStore.put(
        originPlaceId: origin.id,
        destinationPlaceId: destination.id,
        distanceKm: distanceKm,
        source: 'openrouteservice_driving',
      );

      return DistanceResult(
        distanceKm: distanceKm,
        label: 'OpenRouteService driving distance',
        isStraightLineEstimate: false,
      );
    } on SocketException {
      return await fallback.getDistance(origin, destination);
    } on TimeoutException {
      return await fallback.getDistance(origin, destination);
    } on http.ClientException {
      return await fallback.getDistance(origin, destination);
    } on FormatException {
      return await fallback.getDistance(origin, destination);
    }
  }

  static double? _extractDistanceMeters(String responseBody) {
    final decoded = jsonDecode(responseBody);
    if (decoded is! Map<String, dynamic>) return null;

    // Standard JSON format: { "routes": [ { "summary": { "distance": 1234.5 } } ] }
    final routes = decoded['routes'];
    if (routes is List && routes.isNotEmpty) {
      final first = routes.first;
      if (first is Map<String, dynamic>) {
        final summary = first['summary'];
        if (summary is Map<String, dynamic> && summary['distance'] is num) {
          return (summary['distance'] as num).toDouble();
        }
      }
    }

    // GeoJSON format: { "features": [ { "properties": { "summary": { "distance": 1234.5 } } } ] }
    final features = decoded['features'];
    if (features is List && features.isNotEmpty) {
      final first = features.first;
      if (first is Map<String, dynamic>) {
        final properties = first['properties'];
        if (properties is Map<String, dynamic>) {
          final summary = properties['summary'];
          if (summary is Map<String, dynamic> && summary['distance'] is num) {
            return (summary['distance'] as num).toDouble();
          }
        }
      }
    }

    return null;
  }

  @override
  Future<RoadRouteResult> getRoadRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving-car',
  }) async {
    final trimmedKey = _apiKey.trim();
    if (trimmedKey.isEmpty) {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.missingApiKey,
        distanceKm: HaversineDistanceService.computeHaversineKm(
          origin.latitude,
          origin.longitude,
          destination.latitude,
          destination.longitude,
        ),
        statusMessage: 'ORS_API_KEY not set — showing straight-line fallback instead of road route.',
      );
    }

    final cacheKey =
        '$profile:${origin.latitude.toStringAsFixed(4)},${origin.longitude.toStringAsFixed(4)}'
        '->${destination.latitude.toStringAsFixed(4)},${destination.longitude.toStringAsFixed(4)}';
    final cached = _roadRouteCache[cacheKey];
    if (cached != null) return cached;

    final cooldownUntil = _rateLimitedUntil;
    if (cooldownUntil != null && DateTime.now().isBefore(cooldownUntil)) {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.rateLimited,
        statusMessage:
            'Routing rate-limited (HTTP 429) — showing straight-line fallback.',
      );
    }

    try {
      var response = await _postDirectionsGeoJson(
        profile: profile,
        apiKey: trimmedKey,
        origin: origin,
        destination: destination,
      );

      if (response.statusCode == 429) {
        _rateLimitedUntil = DateTime.now().add(const Duration(seconds: 30));
        return RoadRouteResult(
          points: [origin, destination],
          isRoadRouted: false,
          failureKind: RoadRouteFailureKind.rateLimited,
          statusMessage:
              'Routing rate-limited (HTTP 429) — showing straight-line fallback.',
        );
      }

      // If driving-car cannot find a road near an alley/trail/field, retry with
      // foot-walking so we still route to the nearest reachable path.
      if (response.statusCode != 200 && profile != 'foot-walking') {
        final fallbackResponse = await _postDirectionsGeoJson(
          profile: 'foot-walking',
          apiKey: trimmedKey,
          origin: origin,
          destination: destination,
        );
        if (fallbackResponse.statusCode == 200) {
          response = fallbackResponse;
        }
      }

      if (response.statusCode != 200) {
        return RoadRouteResult(
          points: [origin, destination],
          isRoadRouted: false,
          failureKind: RoadRouteFailureKind.noRouteFound,
          statusMessage:
              'No road route found for this location — showing straight-line fallback.',
        );
      }

      final parsed = _extractGeoJsonFeature(response.body);
      if (parsed == null || parsed.points.isEmpty) {
        return RoadRouteResult(
          points: [origin, destination],
          isRoadRouted: false,
          failureKind: RoadRouteFailureKind.noRouteFound,
          statusMessage:
              'No road route found for this location — showing straight-line fallback.',
        );
      }

      final connected = _connectOffRoadEndpoints(
        origin: origin,
        roadPoints: parsed.points,
        destination: destination,
      );
      if (connected.points.length < 2) {
        return RoadRouteResult(
          points: [origin, destination],
          isRoadRouted: false,
          failureKind: RoadRouteFailureKind.noRouteFound,
          statusMessage:
              'No road route found for this location — showing straight-line fallback.',
        );
      }

      final totalDistanceKm = parsed.distanceKm != null
          ? parsed.distanceKm! + connected.extraDistanceKm
          : null;

      final result = RoadRouteResult(
        points: connected.points,
        isRoadRouted: true,
        distanceKm: totalDistanceKm,
        durationMinutes: parsed.durationMinutes,
      );
      if (_roadRouteCache.length >= 250) {
        _roadRouteCache.remove(_roadRouteCache.keys.first);
      }
      _roadRouteCache[cacheKey] = result;
      return result;
    } on SocketException {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.offline,
        statusMessage:
            'No internet connection — showing offline straight-line fallback.',
      );
    } on TimeoutException {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.error,
        statusMessage: 'Routing timed out — showing straight-line fallback.',
      );
    } on http.ClientException {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.offline,
        statusMessage:
            'Network error while routing — showing straight-line fallback.',
      );
    } on FormatException {
      return RoadRouteResult(
        points: [origin, destination],
        isRoadRouted: false,
        failureKind: RoadRouteFailureKind.noRouteFound,
        statusMessage: 'No road route found — showing straight-line fallback.',
      );
    }
  }

  Future<http.Response> _postDirectionsGeoJson({
    required String profile,
    required String apiKey,
    required LatLng origin,
    required LatLng destination,
  }) {
    final url = Uri.parse('$_baseDirectionsUrl/$profile/geojson');
    return _httpClient
        .post(
          url,
          headers: {
            'Authorization': apiKey,
            'Content-Type': 'application/json',
            'Accept': 'application/geo+json, application/json',
          },
          body: jsonEncode({
            'coordinates': [
              [origin.longitude, origin.latitude],
              [destination.longitude, destination.latitude],
            ],
            'radiuses': [-1, -1],
          }),
        )
        .timeout(requestTimeout);
  }

  /// Connects off-road [origin] and/or [destination] pins to the nearest
  /// snapped road endpoints returned by OpenRouteService (`roadPoints.first`
  /// and `roadPoints.last`), matching Google Maps behavior.
  static ({List<LatLng> points, double extraDistanceKm})
      _connectOffRoadEndpoints({
    required LatLng origin,
    required List<LatLng> roadPoints,
    required LatLng destination,
  }) {
    const offRoadThresholdKm = 0.001; // ~1 meter
    final points = <LatLng>[];
    var extraKm = 0.0;

    final startGapKm = HaversineDistanceService.computeHaversineKm(
      origin.latitude,
      origin.longitude,
      roadPoints.first.latitude,
      roadPoints.first.longitude,
    );
    if (startGapKm > offRoadThresholdKm) {
      points.add(origin);
      extraKm += startGapKm;
    }

    points.addAll(roadPoints);

    final endGapKm = HaversineDistanceService.computeHaversineKm(
      roadPoints.last.latitude,
      roadPoints.last.longitude,
      destination.latitude,
      destination.longitude,
    );
    if (endGapKm > offRoadThresholdKm) {
      points.add(destination);
      extraKm += endGapKm;
    }

    if (points.length == 1) {
      points.add(destination);
    }

    return (points: points, extraDistanceKm: extraKm);
  }

  static ({List<LatLng> points, double? distanceKm, double? durationMinutes})?
  _extractGeoJsonFeature(String responseBody) {
    final decoded = jsonDecode(responseBody);
    if (decoded is! Map<String, dynamic>) return null;
    final features = decoded['features'];
    if (features is! List || features.isEmpty) return null;
    final first = features.first;
    if (first is! Map<String, dynamic>) return null;
    final geometry = first['geometry'];
    if (geometry is! Map<String, dynamic>) return null;
    final coords = geometry['coordinates'];
    if (coords is! List) return null;

    final points = <LatLng>[];
    for (final item in coords) {
      if (item is List &&
          item.length >= 2 &&
          item[0] is num &&
          item[1] is num) {
        final lng = (item[0] as num).toDouble();
        final lat = (item[1] as num).toDouble();
        points.add(LatLng(lat, lng));
      }
    }

    double? distanceKm;
    double? durationMinutes;
    final properties = first['properties'];
    if (properties is Map<String, dynamic>) {
      final summary = properties['summary'];
      if (summary is Map<String, dynamic>) {
        if (summary['distance'] is num) {
          distanceKm = (summary['distance'] as num).toDouble() / 1000.0;
        }
        if (summary['duration'] is num) {
          durationMinutes = (summary['duration'] as num).toDouble() / 60.0;
        }
      }
    }

    return (
      points: points,
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
    );
  }

  @override
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      return const GeocodingSearchResult(places: []);
    }

    final trimmedKey = _apiKey.trim();
    if (trimmedKey.isEmpty) {
      return const GeocodingSearchResult(
        places: [],
        statusMessage: 'ORS_API_KEY not set — showing local places only.',
        isOfflineOrUnavailable: true,
      );
    }

    final queryParams = <String, String>{
      'api_key': trimmedKey,
      'text': trimmed,
      'boundary.country': 'PH',
      'size': '8',
      if (focusPoint != null) ...{
        'focus.point.lat': focusPoint.latitude.toString(),
        'focus.point.lon': focusPoint.longitude.toString(),
      },
    };
    final uri = Uri.https(
      'api.heigit.org',
      '/pelias/v1/autocomplete',
      queryParams,
    );

    try {
      final response = await _httpClient
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(requestTimeout);

      if (response.statusCode == 429) {
        return const GeocodingSearchResult(
          places: [],
          statusMessage: 'Search rate-limited (HTTP 429).',
          isOfflineOrUnavailable: true,
        );
      }

      if (response.statusCode != 200) {
        return const GeocodingSearchResult(
          places: [],
          statusMessage: 'Live place search unavailable.',
          isOfflineOrUnavailable: true,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const GeocodingSearchResult(places: []);
      }
      final features = decoded['features'];
      if (features is! List) {
        return const GeocodingSearchResult(places: []);
      }

      final results = <Place>[];
      for (final item in features) {
        if (item is! Map<String, dynamic>) continue;
        final geometry = item['geometry'];
        final properties = item['properties'];
        if (geometry is! Map<String, dynamic> ||
            properties is! Map<String, dynamic>) {
          continue;
        }
        final coords = geometry['coordinates'];
        if (coords is! List ||
            coords.length < 2 ||
            coords[0] is! num ||
            coords[1] is! num) {
          continue;
        }
        final lng = (coords[0] as num).toDouble();
        final lat = (coords[1] as num).toDouble();
        final name = properties['name']?.toString().trim();
        final label = properties['label']?.toString().trim();
        final displayName = (name != null && name.isNotEmpty)
            ? name
            : (label ?? '');
        if (displayName.isEmpty) continue;
        final rawId =
            properties['gid']?.toString() ??
            '${lat.toStringAsFixed(5)}_${lng.toStringAsFixed(5)}';
        results.add(
          Place(
            id: 'ors_$rawId',
            name: displayName,
            category: label != null && label != displayName
                ? label
                : properties['layer']?.toString(),
            latitude: lat,
            longitude: lng,
            source: 'OpenRouteService',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
        );
      }
      return GeocodingSearchResult(places: results);
    } on SocketException {
      return const GeocodingSearchResult(
        places: [],
        statusMessage: 'Offline — showing local places only.',
        isOfflineOrUnavailable: true,
      );
    } on TimeoutException {
      return const GeocodingSearchResult(
        places: [],
        statusMessage: 'Place search timed out.',
        isOfflineOrUnavailable: true,
      );
    } on http.ClientException {
      return const GeocodingSearchResult(
        places: [],
        statusMessage: 'Network error during place search.',
        isOfflineOrUnavailable: true,
      );
    } on FormatException {
      return const GeocodingSearchResult(places: []);
    }
  }
}
