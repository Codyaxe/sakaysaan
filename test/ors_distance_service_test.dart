import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/data/services/distance_cache_store.dart';
import 'package:sakaysaan/data/services/ors_distance_service.dart';
import 'package:sakaysaan/domain/models/data_models.dart';

class _InMemoryDistanceCacheStore implements DistanceCacheStore {
  final Map<String, CachedDistance> _entries = {};

  String _key(String o, String d) => '$o->$d';

  @override
  Future<CachedDistance?> get(
    String originPlaceId,
    String destinationPlaceId,
  ) async {
    return _entries[_key(originPlaceId, destinationPlaceId)];
  }

  @override
  Future<void> put({
    required String originPlaceId,
    required String destinationPlaceId,
    required double distanceKm,
    required String source,
  }) async {
    _entries[_key(originPlaceId, destinationPlaceId)] = CachedDistance(
      originPlaceId: originPlaceId,
      destinationPlaceId: destinationPlaceId,
      distanceKm: distanceKm,
      source: source,
      cachedAt: '2026-01-01T00:00:00Z',
    );
  }
}

void main() {
  const origin = Place(
    id: 'p1',
    name: 'Origin Place',
    category: 'test',
    latitude: 0.1,
    longitude: 0.1,
    source: 'test',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const destination = Place(
    id: 'p2',
    name: 'Destination Place',
    category: 'test',
    latitude: 0.14,
    longitude: 0.14,
    source: 'test',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  const missingCoords = Place(
    id: 'p3',
    name: 'No Coords',
    category: null,
    latitude: null,
    longitude: null,
    source: 'test',
    lastVerified: '2026-01-01',
    isSample: false,
  );

  group('OrsDistanceService', () {
    test('returns cached distance without calling ORS API', () async {
      final cache = _InMemoryDistanceCacheStore();
      await cache.put(
        originPlaceId: 'p1',
        destinationPlaceId: 'p2',
        distanceKm: 7.42,
        source: 'openrouteservice_driving',
      );

      var httpCalled = false;
      final client = MockClient((_) async {
        httpCalled = true;
        return http.Response('{}', 200);
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getDistance(origin, destination);
      expect(httpCalled, isFalse);
      expect(result, isNotNull);
      expect(result!.distanceKm, 7.42);
      expect(result.isStraightLineEstimate, isFalse);
      expect(result.label, contains('cached'));
    });

    test('calls ORS driving-car API and caches result on HTTP 200', () async {
      final cache = _InMemoryDistanceCacheStore();
      var callCount = 0;

      final client = MockClient((request) async {
        callCount++;
        expect(request.url.toString(), contains('directions/driving-car'));
        expect(request.headers['Authorization'], 'test-key');
        return http.Response(
          jsonEncode({
            'routes': [
              {
                'summary': {'distance': 8540.0, 'duration': 900.0},
              },
            ],
          }),
          200,
        );
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final first = await service.getDistance(origin, destination);
      expect(callCount, 1);
      expect(first, isNotNull);
      expect(first!.distanceKm, closeTo(8.54, 0.0001));
      expect(first.isStraightLineEstimate, isFalse);

      // Second call must hit cache and not trigger HTTP again.
      final second = await service.getDistance(origin, destination);
      expect(callCount, 1);
      expect(second!.distanceKm, closeTo(8.54, 0.0001));
      expect(second.isStraightLineEstimate, isFalse);
    });

    test('falls back to haversine straight-line estimate on HTTP 429 and does not cache', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((_) async => http.Response('rate limited', 429));

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getDistance(origin, destination);
      expect(result, isNotNull);
      expect(result!.isStraightLineEstimate, isTrue);
      expect(result.label, 'straight-line estimate');
      expect(await cache.get('p1', 'p2'), isNull);
    });

    test('falls back to haversine straight-line estimate when offline (SocketException)', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((_) async {
        throw const SocketException('No internet');
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getDistance(origin, destination);
      expect(result, isNotNull);
      expect(result!.isStraightLineEstimate, isTrue);
      expect(result.label, 'straight-line estimate');
      expect(await cache.get('p1', 'p2'), isNull);
    });

    test('falls back to haversine when ORS_API_KEY is empty', () async {
      final cache = _InMemoryDistanceCacheStore();
      var httpCalled = false;
      final client = MockClient((_) async {
        httpCalled = true;
        return http.Response('{}', 200);
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: '',
      );

      final result = await service.getDistance(origin, destination);
      expect(httpCalled, isFalse);
      expect(result, isNotNull);
      expect(result!.isStraightLineEstimate, isTrue);
      expect(result.label, 'straight-line estimate');
    });

    test('returns null when either place lacks coordinates', () async {
      final cache = _InMemoryDistanceCacheStore();
      final service = OrsDistanceService(
        cacheStore: cache,
        apiKey: 'test-key',
      );

      expect(await service.getDistance(origin, missingCoords), isNull);
    });
  });

  group('OrsDistanceService.getRoadRoute', () {
    const start = LatLng(13.9411, 121.1631);
    const end = LatLng(13.9511, 121.1731);

    test('parses GeoJSON road-snapped coordinates on HTTP 200', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.heigit.org/openrouteservice/v2/directions/driving-car/geojson',
        );
        expect(request.headers['Authorization'], 'test-key');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['coordinates'], [
          [start.longitude, start.latitude],
          [end.longitude, end.latitude],
        ]);
        expect(body['radiuses'], [-1, -1]);
        return http.Response(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [121.1631, 13.9411],
                    [121.1665, 13.9455],
                    [121.1731, 13.9511],
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getRoadRoute(
        origin: start,
        destination: end,
      );
      expect(result.isRoadRouted, isTrue);
      expect(result.statusMessage, isNull);
      expect(result.points, hasLength(3));
      expect(result.points[1].latitude, closeTo(13.9455, 0.0001));
      expect(result.points[1].longitude, closeTo(121.1665, 0.0001));
    });

    test('uses foot-walking profile when specified', () async {
      final cache = _InMemoryDistanceCacheStore();
      var requestedUrl = '';
      final client = MockClient((request) async {
        requestedUrl = request.url.toString();
        return http.Response(
          jsonEncode({
            'features': [
              {
                'geometry': {
                  'coordinates': [
                    [121.1631, 13.9411],
                    [121.1731, 13.9511],
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getRoadRoute(
        origin: start,
        destination: end,
        profile: 'foot-walking',
      );
      expect(
        requestedUrl,
        'https://api.heigit.org/openrouteservice/v2/directions/foot-walking/geojson',
      );
      expect(result.isRoadRouted, isTrue);
    });

    test('falls back to straight-line endpoints on HTTP 429', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((_) async => http.Response('rate limit', 429));

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getRoadRoute(
        origin: start,
        destination: end,
      );
      expect(result.isRoadRouted, isFalse);
      expect(result.points, [start, end]);
      expect(result.statusMessage, contains('429'));
    });

    test('falls back to straight-line endpoints when offline', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((_) async {
        throw const SocketException('Offline');
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.getRoadRoute(
        origin: start,
        destination: end,
      );
      expect(result.isRoadRouted, isFalse);
      expect(result.points, [start, end]);
      expect(result.statusMessage, contains('No internet connection'));
    });

    test('falls back to straight-line endpoints when ORS_API_KEY is empty',
        () async {
      final cache = _InMemoryDistanceCacheStore();
      var httpCalled = false;
      final client = MockClient((_) async {
        httpCalled = true;
        return http.Response('{}', 200);
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: '',
      );

      final result = await service.getRoadRoute(
        origin: start,
        destination: end,
      );
      expect(httpCalled, isFalse);
      expect(result.isRoadRouted, isFalse);
      expect(result.points, [start, end]);
      expect(result.statusMessage, contains('ORS_API_KEY'));
    });

    test(
      'routes to nearest routable road point and connects off-road origin/destination pins',
      () async {
        final cache = _InMemoryDistanceCacheStore();
        const offRoadOrigin = LatLng(13.9400, 121.1600);
        const nearestOriginRoad = LatLng(13.9411, 121.1631);
        const nearestDestRoad = LatLng(13.9511, 121.1731);
        const offRoadDest = LatLng(13.9550, 121.1780);

        final client = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['radiuses'], [-1, -1]);
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'properties': {
                    'summary': {'distance': 1500.0, 'duration': 240.0},
                  },
                  'geometry': {
                    'coordinates': [
                      [nearestOriginRoad.longitude, nearestOriginRoad.latitude],
                      [121.1680, 13.9460],
                      [nearestDestRoad.longitude, nearestDestRoad.latitude],
                    ],
                  },
                },
              ],
            }),
            200,
          );
        });

        final service = OrsDistanceService(
          cacheStore: cache,
          httpClient: client,
          apiKey: 'test-key',
        );

        final result = await service.getRoadRoute(
          origin: offRoadOrigin,
          destination: offRoadDest,
        );

        expect(result.isRoadRouted, isTrue);
        // Starts at off-road origin -> nearest road -> road vertices -> nearest road -> off-road destination pin
        expect(result.points.first, offRoadOrigin);
        expect(result.points[1], nearestOriginRoad);
        expect(result.points[result.points.length - 2], nearestDestRoad);
        expect(result.points.last, offRoadDest);
        expect(result.points, hasLength(5));
        expect(result.distanceKm, greaterThan(1.5));
      },
    );
  });

  group('OrsDistanceService.searchPlaces', () {
    test('parses ORS geocoding autocomplete features with focus point',
        () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((request) async {
        expect(request.url.host, 'api.heigit.org');
        expect(request.url.path, '/pelias/v1/autocomplete');
        expect(request.url.queryParameters['api_key'], 'test-key');
        expect(request.url.queryParameters['text'], 'SM City Lipa');
        expect(request.url.queryParameters['boundary.country'], 'PH');
        expect(request.url.queryParameters['focus.point.lat'], '13.9411');
        expect(request.url.queryParameters['focus.point.lon'], '121.1631');
        return http.Response(
          jsonEncode({
            'features': [
              {
                'geometry': {
                  'coordinates': [121.164025, 13.953825],
                },
                'properties': {
                  'gid': 'openstreetmap:venue:way/123',
                  'name': 'SM City Lipa',
                  'label': 'SM City Lipa, BT, Philippines',
                  'layer': 'venue',
                },
              },
            ],
          }),
          200,
        );
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.searchPlaces(
        query: 'SM City Lipa',
        focusPoint: const LatLng(13.9411, 121.1631),
      );
      expect(result.isOfflineOrUnavailable, isFalse);
      expect(result.places, hasLength(1));
      expect(result.places.first.name, 'SM City Lipa');
      expect(result.places.first.category, 'SM City Lipa, BT, Philippines');
      expect(result.places.first.latitude, closeTo(13.953825, 0.0001));
      expect(result.places.first.longitude, closeTo(121.164025, 0.0001));
    });

    test('returns empty with message when offline', () async {
      final cache = _InMemoryDistanceCacheStore();
      final client = MockClient((_) async {
        throw const SocketException('Offline');
      });

      final service = OrsDistanceService(
        cacheStore: cache,
        httpClient: client,
        apiKey: 'test-key',
      );

      final result = await service.searchPlaces(query: 'SM City Lipa');
      expect(result.places, isEmpty);
      expect(result.isOfflineOrUnavailable, isTrue);
      expect(result.statusMessage, contains('Offline'));
    });
  });
}
