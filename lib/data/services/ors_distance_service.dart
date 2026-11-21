import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/models/data_models.dart';
import '../../domain/services/distance_service.dart';
import 'distance_cache_store.dart';

class OrsDistanceService implements DistanceService {
  OrsDistanceService({
    required this.cacheStore,
    http.Client? httpClient,
    String? apiKey,
    this.requestTimeout = const Duration(seconds: 8),
    this.fallback = const HaversineDistanceService(),
  }) : _httpClient = httpClient ?? http.Client(),
       _apiKey = apiKey ?? const String.fromEnvironment('ORS_API_KEY');

  static const String _directionsEndpoint =
      'https://api.openrouteservice.org/v2/directions/driving-car';

  final DistanceCacheStore cacheStore;
  final http.Client _httpClient;
  final String _apiKey;
  final Duration requestTimeout;
  final HaversineDistanceService fallback;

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
}
