import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
}
