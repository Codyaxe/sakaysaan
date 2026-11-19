import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sakaysaan/domain/validation/data_validator.dart';

Map<String, dynamic> _validDataset({bool isSample = false}) {
  return {
    'meta.json': {
      'data_version': '1.0.0',
      'bounding_box': {
        'min_lat': 0.0,
        'max_lat': 1.0,
        'min_lng': 0.0,
        'max_lng': 1.0,
      },
      'source': 'unit_test',
      'last_verified': '2026-01-01',
      'is_sample': isSample,
    },
    'places.json': <Map<String, dynamic>>[
      {
        'id': 'p1',
        'name': 'Place 1',
        'category': 'landmark',
        'latitude': 0.2,
        'longitude': 0.2,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
      {
        'id': 'p2',
        'name': 'Place 2',
        'category': null,
        'latitude': null,
        'longitude': null,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'jeepney_routes.json': <Map<String, dynamic>>[
      {
        'id': 'r1',
        'code': 'R-01',
        'name': 'Route 1',
        'origin': 'Place 1',
        'destination': 'Place 2',
        'notes': null,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'route_stops.json': <Map<String, dynamic>>[
      {
        'id': 's1',
        'route_id': 'r1',
        'stop_order': 1,
        'stop_name': 'Stop 1',
        'latitude': 0.2,
        'longitude': 0.2,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'tricycle_zones.json': <Map<String, dynamic>>[
      {
        'id': 'z1',
        'name': 'Zone 1',
        'description': 'Test zone',
        'boundary_notes': null,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'tricycle_zone_places.json': <Map<String, dynamic>>[
      {
        'id': 'tzp1',
        'zone_id': 'z1',
        'place_id': 'p1',
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'fare_rules.json': <Map<String, dynamic>>[
      {
        'id': 'fr1',
        'mode': 'jeepney',
        'fare_type': 'distance_based',
        'base_fare': 10.0,
        'base_distance_km': 2.0,
        'per_additional_km': 1.5,
        'discount_pct': 20.0,
        'effective_date': '2026-01-01',
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'fixed_fares.json': <Map<String, dynamic>>[
      {
        'id': 'ff1',
        'mode': 'tricycle',
        'origin_place_id': 'p1',
        'destination_place_id': 'p2',
        'fare': 20.0,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'fare_history.json': <Map<String, dynamic>>[
      {
        'id': 'fh1',
        'mode': 'jeepney',
        'old_fare': 9.0,
        'new_fare': 10.0,
        'effective_date': '2026-01-01',
        'announcement_text': 'Test announcement',
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
    'travel_time_rules.json': <Map<String, dynamic>>[
      {
        'id': 'tt1',
        'mode': 'jeepney',
        'avg_speed_kmh': 20.0,
        'notes': null,
        'source': 'unit_test',
        'last_verified': '2026-01-01',
        'is_sample': isSample,
      },
    ],
  };
}

void main() {
  group('DataValidator against assets/data/', () {
    test('current assets/data/ passes non-release validation', () {
      final parsed = <String, dynamic>{};
      for (final fileName in DataValidator.requiredFiles) {
        final file = File('assets/data/$fileName');
        expect(file.existsSync(), isTrue, reason: '$fileName should exist');
        parsed[fileName] = jsonDecode(file.readAsStringSync());
      }

      final debugResult =
          DataValidator.validateDataset(parsed, isRelease: false);
      expect(
        debugResult.isValid,
        isTrue,
        reason: debugResult.issues.map((e) => e.toString()).join('\n'),
      );
    });

    test('current sample assets/data/ fails release validation', () {
      final parsed = <String, dynamic>{};
      for (final fileName in DataValidator.requiredFiles) {
        final file = File('assets/data/$fileName');
        parsed[fileName] = jsonDecode(file.readAsStringSync());
      }

      final releaseResult =
          DataValidator.validateDataset(parsed, isRelease: true);
      expect(releaseResult.isValid, isFalse);
      expect(
        releaseResult.issues.any(
          (i) => i.message.contains('is_sample'),
        ),
        isTrue,
      );
    });
  });

  group('DataValidator failure cases', () {
    test('passes a valid non-sample dataset in release mode', () {
      final result = DataValidator.validateDataset(
        _validDataset(isSample: false),
        isRelease: true,
      );
      expect(result.isValid, isTrue);
    });

    test('fails when required fields are missing', () {
      final data = _validDataset();
      (data['places.json'] as List<dynamic>)[0] = {
        'id': 'p1',
        // missing name, source, last_verified
      };

      final result = DataValidator.validateDataset(data);
      expect(result.isValid, isFalse);
      final messages = result.issues.map((e) => e.toString()).join('\n');
      expect(messages, contains('[places.json] record #1 (id: p1)'));
      expect(messages, contains('"name"'));
      expect(messages, contains('"source"'));
      expect(messages, contains('"last_verified"'));
    });

    test('fails on unresolved foreign keys', () {
      final data = _validDataset();
      (data['route_stops.json'] as List<dynamic>).add({
        'id': 's_bad',
        'route_id': 'nonexistent_route',
        'stop_order': 2,
        'stop_name': 'Bad Stop',
        'latitude': null,
        'longitude': null,
      });
      (data['tricycle_zone_places.json'] as List<dynamic>).add({
        'id': 'tzp_bad',
        'zone_id': 'bad_zone',
        'place_id': 'bad_place',
      });
      (data['fixed_fares.json'] as List<dynamic>).add({
        'id': 'ff_bad',
        'mode': 'tricycle',
        'origin_place_id': 'bad_origin',
        'destination_place_id': 'bad_dest',
        'fare': 15.0,
        'source': 'test',
        'last_verified': '2026-01-01',
      });

      final result = DataValidator.validateDataset(data);
      expect(result.isValid, isFalse);
      final messages = result.issues.map((e) => e.toString()).join('\n');
      expect(messages, contains('nonexistent_route'));
      expect(messages, contains('bad_zone'));
      expect(messages, contains('bad_place'));
      expect(messages, contains('bad_origin'));
      expect(messages, contains('bad_dest'));
    });

    test('fails when coordinates are outside meta.json bounding box', () {
      final data = _validDataset();
      (data['places.json'] as List<dynamic>).add({
        'id': 'p_oob',
        'name': 'Out of bounds',
        'category': null,
        'latitude': 5.0,
        'longitude': 0.5,
        'source': 'test',
        'last_verified': '2026-01-01',
      });
      (data['route_stops.json'] as List<dynamic>).add({
        'id': 's_oob',
        'route_id': 'r1',
        'stop_order': 2,
        'stop_name': 'Out of bounds stop',
        'latitude': 0.5,
        'longitude': -2.0,
      });

      final result = DataValidator.validateDataset(data);
      expect(result.isValid, isFalse);
      final messages = result.issues.map((e) => e.toString()).join('\n');
      expect(messages, contains('[places.json] record #3 (id: p_oob)'));
      expect(messages, contains('outside meta.json bounding box'));
      expect(messages, contains('[route_stops.json] record #2 (id: s_oob)'));
    });

    test('fails on negative fares', () {
      final data = _validDataset();
      ((data['fare_rules.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['base_fare'] = -5.0;
      ((data['fixed_fares.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['fare'] = -1.0;
      ((data['fare_history.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['new_fare'] = -2.0;

      final result = DataValidator.validateDataset(data);
      expect(result.isValid, isFalse);
      final messages = result.issues.map((e) => e.toString()).join('\n');
      expect(messages, contains('[fare_rules.json]'));
      expect(messages, contains('[fixed_fares.json]'));
      expect(messages, contains('[fare_history.json]'));
      expect(messages, contains('cannot be negative'));
    });

    test('fails on non-ISO effective_date', () {
      final data = _validDataset();
      ((data['fare_rules.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['effective_date'] = '01/15/2026';
      ((data['fare_history.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['effective_date'] = '2026-02-30';

      final result = DataValidator.validateDataset(data);
      expect(result.isValid, isFalse);
      final messages = result.issues.map((e) => e.toString()).join('\n');
      expect(messages, contains('01/15/2026'));
      expect(messages, contains('2026-02-30'));
      expect(messages, contains('not valid ISO date format'));
    });

    test('fails in release mode when any record has is_sample true', () {
      final data = _validDataset(isSample: false);
      ((data['jeepney_routes.json'] as List<dynamic>)[0]
          as Map<String, dynamic>)['is_sample'] = true;

      final debugResult = DataValidator.validateDataset(data, isRelease: false);
      expect(debugResult.isValid, isTrue);

      final releaseResult =
          DataValidator.validateDataset(data, isRelease: true);
      expect(releaseResult.isValid, isFalse);
      expect(
        releaseResult.issues.first.toString(),
        contains('[jeepney_routes.json] record #1 (id: r1)'),
      );
      expect(
        releaseResult.issues.first.toString(),
        contains('release builds'),
      );
    });
  });
}
