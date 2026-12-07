import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:sakaysaan/core/providers/app_providers.dart';
import 'package:sakaysaan/data/services/gemini_assistant_service.dart';
import 'package:sakaysaan/domain/models/data_models.dart';
import 'package:sakaysaan/domain/repositories/transit_repository.dart';
import 'package:sakaysaan/domain/services/assistant_service.dart';
import 'package:sakaysaan/domain/services/assistant_tools.dart';
import 'package:sakaysaan/domain/services/distance_service.dart';
import 'package:sakaysaan/domain/services/fare_calculator.dart';
import 'package:sakaysaan/domain/services/trip_planner_service.dart';
import 'package:sakaysaan/features/assistant/assistant_screen.dart';
import 'package:sakaysaan/features/explore/explore_providers.dart';
import 'package:sakaysaan/features/explore/explore_screen.dart';

class _EmptyTransitRepository implements TransitRepository {
  @override
  Future<DataMeta?> getMeta() async => null;

  @override
  Future<List<Place>> getPlaces() async => const [];

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async =>
      const [];

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async => null;

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async => const [];

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async =>
      const [];

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async => null;

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async => const [];

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async => null;

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async => null;

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async => null;

  @override
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async => const [];

  @override
  Future<DataStatusSummary> getDataStatusSummary() async =>
      const DataStatusSummary(
        dataVersion: null,
        tableCounts: {},
        routesWithZeroStops: 0,
        placesLackingCoordinates: 0,
        oldestLastVerified: null,
        hasSampleData: false,
      );
}

class _PopulatedTransitRepository extends _EmptyTransitRepository {
  @override
  Future<List<Place>> getPlaces() async => const [
        Place(
          id: 'sm_lipa',
          name: 'SM City Lipa',
          category: 'Mall',
          latitude: 13.9565,
          longitude: 121.1636,
          source: 'Local dataset',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
        Place(
          id: 'unrelated_palengke',
          name: 'Tanauan Market',
          category: 'Market',
          latitude: 14.0860,
          longitude: 121.1500,
          source: 'Local dataset',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async => const [
        JeepneyRoute(
          id: 'r_lipa_01',
          code: 'LIPA-01',
          name: 'Lipa National Highway',
          origin: 'Robinsons Place Lipa',
          destination: 'SM City Lipa',
          notes: null,
          source: 'LTFRB Lipa',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
        JeepneyRoute(
          id: 'r_other',
          code: 'TAN-99',
          name: 'Tanauan Loop',
          origin: 'Tanauan Market',
          destination: 'Balete',
          notes: null,
          source: 'LTFRB Batangas',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async {
    if (routeId == 'r_lipa_01') {
      return const [
        RouteStop(
          id: 's1',
          routeId: 'r_lipa_01',
          stopOrder: 1,
          stopName: 'SM City Lipa Terminal',
          latitude: 13.9562,
          longitude: 121.1633,
          source: 'LTFRB Lipa',
          lastVerified: '2026-01-01',
          isSample: false,
        ),
      ];
    }
    return const [];
  }

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async {
    if (mode == TransportMode.jeepney) {
      return FareCalculator.defaultJeepneyRule;
    }
    return null;
  }

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async {
    if (mode == TransportMode.jeepney) {
      return const TravelTimeRule(
        id: 'tt_jeep',
        mode: TransportMode.jeepney,
        avgSpeedKmh: 20.0,
        notes: null,
        source: 'Lipa Traffic Study',
        lastVerified: '2026-01-01',
        isSample: false,
      );
    }
    return null;
  }
}

void main() {
  test('refuses to call Gemini and refuses to answer when context is empty', () async {
    var apiCalled = false;
    final mockClient = MockClient((request) async {
      apiCalled = true;
      return http.Response('{}', 200);
    });

    final emptyService = GeminiAssistantService(
      repository: _EmptyTransitRepository(),
      httpClient: mockClient,
      apiKey: 'test-key',
    );

    final emptyReply = await emptyService.ask('What is the fare to SM City Lipa?');
    expect(apiCalled, isFalse);
    expect(emptyReply.text, contains('no data for that trip'));
    expect(emptyReply.citations, isEmpty);

    // Populated DB, but user asks about unmatched locations -> still refuses without calling Gemini
    final populatedService = GeminiAssistantService(
      repository: _PopulatedTransitRepository(),
      httpClient: mockClient,
      apiKey: 'test-key',
    );

    final unmatchedReply = await populatedService.ask(
      'What is the jeepney fare from Cubao to Atlantis?',
    );
    expect(apiCalled, isFalse);
    expect(unmatchedReply.text, contains('no data for that trip'));
    expect(unmatchedReply.citations, isEmpty);
  });

  test('calls gemini-3.5-flash-lite with only matching SQLite records, strict system prompt, and returns citations', () async {
    late Uri capturedUri;
    late Map<String, String> capturedHeaders;
    late Map<String, dynamic> capturedBody;

    final mockClient = MockClient((request) async {
      capturedUri = request.url;
      capturedHeaders = request.headers;
      capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': 'Take LIPA-01 (Lipa National Highway) to SM City Lipa.',
                  },
                ],
              },
            },
          ],
        }),
        200,
      );
    });

    final service = GeminiAssistantService(
      repository: _PopulatedTransitRepository(),
      httpClient: mockClient,
      apiKey: 'secret-test-key',
    );

    expect(service.model, 'gemini-3.5-flash-lite');

    final reply = await service.ask('How do I get to SM City Lipa?');
    expect(
      capturedUri.toString(),
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent',
    );
    expect(capturedHeaders['x-goog-api-key'], 'secret-test-key');

    final sysPrompt =
        ((capturedBody['system_instruction'] as Map<String, dynamic>)['parts']
            as List<dynamic>)
            .first['text'] as String;
    expect(sysPrompt.toLowerCase(), contains('answer only from the provided records'));
    expect(sysPrompt.toLowerCase(), contains('no data for that trip'));
    expect(sysPrompt.toLowerCase(), contains('never suggest a route, fare, or time'));

    final sentContext =
        ((capturedBody['contents'] as List<dynamic>).first['parts']
            as List<dynamic>)
            .first['text'] as String;
    expect(sentContext, contains('SM City Lipa'));
    expect(sentContext, contains('LIPA-01'));
    // Unrelated records MUST NOT be sent
    expect(sentContext, isNot(contains('TAN-99')));
    expect(sentContext, isNot(contains('Tanauan Market')));

    expect(reply.text, contains('LIPA-01'));
    expect(reply.citations, contains('Place: SM City Lipa'));
    expect(
      reply.citations,
      contains('Jeepney Route: LIPA-01 (Lipa National Highway)'),
    );
  });

  test('supports tool calls and collects grounded citations in reply', () async {
    var callCount = 0;
    final repo = _PopulatedTransitRepository();
    final toolbox = AssistantToolbox(
      repository: repo,
      geocodingService: const NoOpGeocodingService(),
      tripPlannerService: DefaultTripPlannerService(
        repository: repo,
        roadRouteService: const HaversineDistanceService(),
        fareCalculator: const FareCalculator(),
      ),
    );

    final mockClient = MockClient((request) async {
      callCount++;
      if (callCount == 1) {
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'functionCall': {
                        'name': 'search_place',
                        'args': {'query': 'SM City Lipa'},
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'SM City Lipa is at 13.9565, 121.1636 via LIPA-01.'},
                ],
              },
            },
          ],
        }),
        200,
      );
    });

    final service = GeminiAssistantService(
      repository: repo,
      toolbox: toolbox,
      httpClient: mockClient,
      apiKey: 'secret-test-key',
    );

    final container = ProviderContainer(
      overrides: [
        transitRepositoryProvider.overrideWithValue(repo),
        assistantServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);

    await testerPumpAssistantUi(
      container: container,
    );
  });

  testWidgets(
    'AssistantScreen hides "Based on:" footer while keeping grounded citations on service reply',
    (tester) async {
      final repo = _PopulatedTransitRepository();
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Minimum jeepney fare is PHP 14.00.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAssistantService(
        repository: repo,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      final directReply = await service.ask('What is the jeepney fare?');
      expect(directReply.citations, isNotEmpty);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transitRepositoryProvider.overrideWithValue(repo),
            assistantServiceProvider.overrideWithValue(service),
          ],
          child: const MaterialApp(home: Scaffold(body: AssistantScreen())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField),
        'What is the jeepney fare?',
      );
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.text('Minimum jeepney fare is PHP 14.00.'), findsOneWidget);
      expect(find.textContaining('Based on:'), findsNothing);
    },
  );

  mainToolFallbackTests();
}

Future<void> testerPumpAssistantUi({
  required ProviderContainer container,
}) async {
  final reply = await container
      .read(assistantServiceProvider)
      .ask('Where is SM City Lipa?');
  expect(reply.text, contains('13.9565'));
  expect(reply.citations, contains('SM City Lipa (Local dataset)'));
}

class _SmLipaFallbackGeocodingService implements GeocodingService {
  @override
  Future<GeocodingSearchResult> searchPlaces({
    required String query,
    LatLng? focusPoint,
  }) async {
    if (query.toLowerCase().contains('sm lipa')) {
      return const GeocodingSearchResult(
        places: [
          Place(
            id: 'ors_sm_lipa',
            name: 'SM City Lipa',
            category: 'Mall, Lipa City',
            latitude: 13.9565,
            longitude: 121.1636,
            source: 'OpenRouteService',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
        ],
      );
    }
    return const GeocodingSearchResult(places: []);
  }
}

void mainToolFallbackTests() {
  test(
    'uses tool-backed search_place lookup by default when place is not in SQLite, and still refuses unknown places',
    () async {
      final repo = _EmptyTransitRepository();
      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: _SmLipaFallbackGeocodingService(),
        tripPlannerService: DefaultTripPlannerService(
          repository: repo,
          roadRouteService: const HaversineDistanceService(),
          fareCalculator: const FareCalculator(),
        ),
        readUserCoordinate: () => const LatLng(13.9410, 121.1510),
      );

      var apiCallCount = 0;
      late String capturedPromptText;
      final mockClient = MockClient((request) async {
        apiCallCount++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        capturedPromptText =
            ((body['contents'] as List<dynamic>).first['parts']
                    as List<dynamic>)
                .first['text']
                .toString();
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text':
                          'Resolved SM City Lipa at 13.9565, 121.1636 from search_place.',
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAssistantService(
        repository: repo,
        toolbox: toolbox,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      // Unknown place even via search_place -> still refuses without calling Gemini
      final unknownReply = await service.ask('I want to go to Atlantis');
      expect(apiCallCount, 0);
      expect(unknownReply.text, contains('no data for that trip'));

      // Unlisted in SQLite ("SM Lipa"), resolved via search_place -> calls Gemini with coordinates
      final smReply = await service.ask('I want to go to SM Lipa');
      expect(apiCallCount, 1);
      expect(capturedPromptText, contains('TOOL_SEARCH_PLACE_RESULTS'));
      expect(capturedPromptText, contains('SM City Lipa'));
      expect(capturedPromptText, contains('USER_CURRENT_GPS'));
      expect(smReply.citations, contains('SM City Lipa (OpenRouteService)'));
    },
  );

  test(
    'chains get_user_location -> plan_trip -> load_trip_on_map during ask()',
    () async {
      final repo = _PopulatedTransitRepository();
      TripPlanOption? loadedOption;
      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: DefaultTripPlannerService(
          repository: repo,
          roadRouteService: const HaversineDistanceService(),
          fareCalculator: const FareCalculator(),
        ),
        fetchUserLocation: () async => const LatLng(13.9415, 121.1515),
        onLoadTripOnMap: (option) {
          loadedOption = option;
        },
      );

      var round = 0;
      String? plannedOptionId;
      final mockClient = MockClient((request) async {
        round++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final contents = body['contents'] as List<dynamic>;

        if (round == 1) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'functionCall': {'name': 'get_user_location', 'args': {}}},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (round == 2) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'plan_trip',
                          'args': {
                            'origin_lat': 13.9415,
                            'origin_lng': 121.1515,
                            'origin_name': 'Current Location',
                            'destination_lat': 13.9565,
                            'destination_lng': 121.1636,
                            'destination_name': 'SM City Lipa',
                            'max_walking_km': 3.0,
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (round == 3) {
          final lastUserParts =
              (contents.last as Map<String, dynamic>)['parts'] as List<dynamic>;
          final fnResp = (lastUserParts.first
              as Map<String, dynamic>)['functionResponse'] as Map<String, dynamic>;
          final respData =
              (fnResp['response'] as Map<String, dynamic>)['data']
                  as Map<String, dynamic>;
          final opts = respData['options'] as List<dynamic>;
          plannedOptionId =
              (opts.first as Map<String, dynamic>)['option_id'] as String;

          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'load_trip_on_map',
                          'args': {'option_id': plannedOptionId},
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Route to SM City Lipa is now loaded on the map.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAssistantService(
        repository: repo,
        toolbox: toolbox,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      final reply = await service.ask('Route me to SM City Lipa');
      expect(round, 4);
      expect(loadedOption, isNotNull);
      expect(loadedOption!.optionId, plannedOptionId);
      expect(reply.text, contains('loaded on the map'));
      expect(reply.citations, contains('User GPS location'));
    },
  );

  test(
    'streams live thoughts, isolates native thought parts, and strips polylines from plan_trip Gemini payload',
    () async {
      final repo = _PopulatedTransitRepository();
      TripPlanOption? loadedOption;
      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: DefaultTripPlannerService(
          repository: repo,
          roadRouteService: const HaversineDistanceService(),
          fareCalculator: const FareCalculator(),
        ),
        fetchUserLocation: () async => const LatLng(13.9415, 121.1515),
        onLoadTripOnMap: (option) {
          loadedOption = option;
        },
      );

      var round = 0;
      var sawPlanTripPolylineKey = false;
      String? plannedOptionId;
      final mockClient = MockClient((request) async {
        round++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final genConfig = body['generationConfig'] as Map<String, dynamic>;
        expect(genConfig['thinkingConfig'], equals({'includeThoughts': true}));

        final contents = body['contents'] as List<dynamic>;
        if (round == 1) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'thought': true,
                        'text': 'Looking up coordinates for SM City Lipa first.',
                      },
                      {
                        'functionCall': {
                          'name': 'search_place',
                          'args': {'query': 'SM City Lipa'},
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (round == 2) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'plan_trip',
                          'args': {
                            'origin_lat': 13.9415,
                            'origin_lng': 121.1515,
                            'origin_name': 'Current Location',
                            'destination_lat': 13.9565,
                            'destination_lng': 121.1636,
                            'destination_name': 'SM City Lipa',
                            'max_walking_km': 3.0,
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        if (round == 3) {
          final lastUserParts =
              (contents.last as Map<String, dynamic>)['parts'] as List<dynamic>;
          final fnResp = (lastUserParts.first
              as Map<String, dynamic>)['functionResponse'] as Map<String, dynamic>;
          final respData =
              (fnResp['response'] as Map<String, dynamic>)['data']
                  as Map<String, dynamic>;
          final opts = respData['options'] as List<dynamic>;
          final firstOpt = opts.first as Map<String, dynamic>;
          plannedOptionId = firstOpt['option_id'] as String;
          final legs = firstOpt['legs'] as List<dynamic>;
          sawPlanTripPolylineKey = legs.any(
            (l) => (l as Map<String, dynamic>).containsKey('polyline'),
          );

          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'load_trip_on_map',
                          'args': {'option_id': plannedOptionId},
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'thought': true,
                      'text': 'Route is planned and loaded onto the map.',
                    },
                    {'text': 'Walk to SM City Lipa is ready on the map.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final streamedThoughts = <String>[];
      final service = GeminiAssistantService(
        repository: repo,
        toolbox: toolbox,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      final reply = await service.ask(
        'Navigate me to SM City Lipa',
        onThought: streamedThoughts.add,
      );

      expect(sawPlanTripPolylineKey, isFalse);
      expect(loadedOption, isNotNull);
      expect(loadedOption!.legs.first.polyline.length, greaterThanOrEqualTo(2));
      expect(
        reply.text,
        equals('Walk to SM City Lipa is ready on the map.'),
      );
      expect(reply.text, isNot(contains('Looking up coordinates')));
      expect(reply.thoughts, equals(streamedThoughts));
      expect(
        reply.thoughts,
        containsAll([
          'Searching local transit records...',
          'Thinking (step 1)...',
          'Looking up coordinates for SM City Lipa first.',
          'Searching place: "SM City Lipa"...',
          'Route is planned and loaded onto the map.',
        ]),
      );
      expect(
        reply.thoughts.any((t) => t.startsWith('Planning trip:')),
        isTrue,
      );
      expect(reply.thoughts, contains('Route loaded onto map'));
    },
  );

  test(
    'bounds fixed-fare lookups and ranks exact BGC/Market Market match first among 100+ Market places',
    () async {
      final repo = _ManyMarketPlacesRepository();
      var capturedPromptText = '';
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final contents = body['contents'] as List<dynamic>;
        final parts = (contents.first as Map<String, dynamic>)['parts'] as List;
        capturedPromptText = (parts.first as Map<String, dynamic>)['text'] as String;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Head to BGC/Market Market.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAssistantService(
        repository: repo,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      final reply = await service.ask('navigate me to BGC Market Market');
      expect(reply.text, contains('BGC/Market Market'));
      // Bounded fallback (6*5*11 = 330 max) instead of 101*100*11 = 111,100 queries.
      expect(repo.fixedFareCalls, lessThanOrEqualTo(330));

      final placesSection = capturedPromptText
          .split('PLACES:')
          .last
          .split('\n')
          .where((l) => l.startsWith('- '))
          .toList();
      expect(placesSection, isNotEmpty);
      expect(placesSection.first, contains('name=BGC/Market Market'));
    },
  );

  testWidgets(
    'AssistantScreen shows collapsible Thoughts toggle on replies and expands thought steps on tap',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantServiceProvider.overrideWithValue(
              const _FakeThoughtAssistantService(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AssistantScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Navigate to BGC');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.text('Thoughts (2 steps)'), findsOneWidget);
      expect(
        find.text('1. Searching local transit records...'),
        findsNothing,
      );

      await tester.tap(find.text('Thoughts (2 steps)'));
      await tester.pumpAndSettle();

      expect(
        find.text('1. Searching local transit records...'),
        findsOneWidget,
      );
      expect(find.text('2. Found 1 route option(s)'), findsOneWidget);
    },
  );

  test(
    'searchPlace matches Market Market variations via bigrams for "bgc market market" and deduplicates repeated tokens',
    () async {
      final repo = _MarketVariationsRepository();
      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: DefaultTripPlannerService(
          repository: repo,
          roadRouteService: const HaversineDistanceService(),
          fareCalculator: const FareCalculator(),
        ),
      );

      final bgcMM = await toolbox.searchPlace(query: 'bgc market market');
      expect(bgcMM.success, isTrue);
      final bgcNames = [
        for (final m in bgcMM.data['matches'] as List<dynamic>)
          (m as Map<String, dynamic>)['name'] as String,
      ];
      expect(
        bgcNames,
        containsAll(['Market Market', 'Market Market Transport Hub']),
      );
      expect(bgcNames, isNot(contains('678 Wet & Dry Market')));

      final mm = await toolbox.searchPlace(query: 'market market');
      expect(mm.success, isTrue);
      final mmNames = [
        for (final m in mm.data['matches'] as List<dynamic>)
          (m as Map<String, dynamic>)['name'] as String,
      ];
      expect(mmNames.first, equals('Market Market'));
      expect(mmNames, isNot(contains('678 Wet & Dry Market')));
    },
  );

  test(
    'GeminiAssistantService attaches suggestedOptions across multiple plan_trip calls with intact polylines',
    () async {
      final repo = _PopulatedTransitRepository();
      final toolbox = AssistantToolbox(
        repository: repo,
        geocodingService: const NoOpGeocodingService(),
        tripPlannerService: DefaultTripPlannerService(
          repository: repo,
          roadRouteService: const HaversineDistanceService(),
          fareCalculator: const FareCalculator(),
        ),
        fetchUserLocation: () async => const LatLng(13.9415, 121.1515),
      );

      var round = 0;
      final mockClient = MockClient((request) async {
        round++;
        if (round == 1) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'plan_trip',
                          'args': {
                            'origin_lat': 13.9415,
                            'origin_lng': 121.1515,
                            'origin_name': 'Current Location',
                            'destination_lat': 13.9565,
                            'destination_lng': 121.1636,
                            'destination_name': 'Market Market Transport Hub',
                            'max_walking_km': 3.0,
                          },
                        },
                      },
                      {
                        'functionCall': {
                          'name': 'plan_trip',
                          'args': {
                            'origin_lat': 13.9415,
                            'origin_lng': 121.1515,
                            'origin_name': 'Current Location',
                            'destination_lat': 13.9570,
                            'destination_lng': 121.1640,
                            'destination_name': 'Market Market NB/Staffhouse',
                            'max_walking_km': 3.0,
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Here are two route options you can preview.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAssistantService(
        repository: repo,
        toolbox: toolbox,
        httpClient: mockClient,
        apiKey: 'secret-test-key',
      );

      final reply = await service.ask('Navigate me to SM City Lipa');
      expect(reply.suggestedOptions.length, 2);
      expect(
        reply.suggestedOptions.map((o) => o.destinationName),
        containsAll([
          'Market Market Transport Hub',
          'Market Market NB/Staffhouse',
        ]),
      );
      expect(
        reply.suggestedOptions.first.legs.first.polyline.length,
        greaterThanOrEqualTo(2),
      );
    },
  );

  testWidgets(
    'AssistantScreen renders Preview on map cards and tapping loads that option into ExploreUiNotifier',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          assistantServiceProvider.overrideWithValue(
            _FakeThoughtAssistantService(options: [_samplePreviewOption]),
          ),
          selectedTabProvider.overrideWith(() => _SpyTabNotifier()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: AssistantScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Navigate to Market Market');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.text('Preview on map'), findsOneWidget);
      expect(find.textContaining('BGC-15'), findsOneWidget);
      expect(find.textContaining('Based on:'), findsNothing);

      await tester.tap(find.text('Preview on map'));
      await tester.pumpAndSettle();

      expect(container.read(selectedTabProvider), 0);
      expect(
        container.read(exploreUiProvider).createdStops,
        isNotEmpty,
      );
    },
  );

  testWidgets(
    'Explore AI sheet renders Thoughts dropdown, Preview on map cards, and no Based on footer',
    (tester) async {
      final repo = _MarketVariationsRepository();
      final container = ProviderContainer(
        overrides: [
          transitRepositoryProvider.overrideWithValue(repo),
          mapTileProviderProvider.overrideWithValue(_TestTileProvider()),
          assistantServiceProvider.overrideWithValue(
            _FakeThoughtAssistantService(options: [_samplePreviewOption]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ExploreScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Ask SakaySaan AI'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.widgetWithText(TextField, 'Ask the AI where do you want to go?'),
        'Navigate to Market Market',
      );
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Thoughts (2 steps)'), findsOneWidget);
      expect(find.text('Preview on map'), findsOneWidget);
      expect(find.textContaining('Based on:'), findsNothing);

      await tester.tap(find.text('Thoughts (2 steps)'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('1. Searching local transit records...'),
        findsOneWidget,
      );
      expect(find.text('2. Found 1 route option(s)'), findsOneWidget);
    },
  );
}

const _samplePreviewOption = TripPlanOption(
  optionId: 'opt_preview_1',
  label: 'balanced',
  originName: 'PITX',
  origin: LatLng(14.5110, 120.9917),
  destinationName: 'Market Market Transport Hub',
  destination: LatLng(14.5472, 121.0554),
  legs: [
    TripPlanLeg(
      mode: PlannedLegMode.jeepney,
      fromName: 'PITX',
      toName: 'Market Market Transport Hub',
      from: LatLng(14.5110, 120.9917),
      to: LatLng(14.5472, 121.0554),
      distanceKm: 12.4,
      durationMinutes: 35,
      fare: 45,
      isEstimate: false,
      polyline: [LatLng(14.5110, 120.9917), LatLng(14.5472, 121.0554)],
      jeepneyRoute: JeepneyRoute(
        id: 'route_bgc_15',
        code: 'BGC-15',
        name: 'Route 15: BGC - PITX',
        origin: 'PITX',
        destination: 'Market Market',
        mode: TransportMode.bus,
        notes: null,
        source: 'test',
        lastVerified: '2026-12-07',
        isSample: false,
      ),
    ),
  ],
  totalFarePhp: 45,
  totalDistanceKm: 12.4,
  totalDurationMinutes: 35,
  walkingDistanceKm: 0.1,
  transfers: 0,
  fareIsEstimate: false,
);

class _SpyTabNotifier extends SelectedTabNotifier {
  @override
  int build() => 2;
}

class _TestTileProvider extends TileProvider {
  static final _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentPng);
  }
}

class _MarketVariationsRepository extends _EmptyTransitRepository {
  @override
  Future<List<Place>> getPlaces() async => const [
        Place(
          id: 'p_mm_1',
          name: 'Market Market',
          category: 'Bus Stop',
          latitude: 14.549241,
          longitude: 121.055349,
          source: 'BiyaheLink / OSM',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
        Place(
          id: 'p_mm_2',
          name: 'Market Market Transport Hub',
          category: 'Bus Stop',
          latitude: 14.547252,
          longitude: 121.055360,
          source: 'BiyaheLink / OSM',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
        Place(
          id: 'p_678',
          name: '678 Wet & Dry Market',
          category: 'Jeepney Stop',
          latitude: 14.423514,
          longitude: 120.964470,
          source: 'BiyaheLink / OSM',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
      ];
}

class _ManyMarketPlacesRepository extends _EmptyTransitRepository {
  int fixedFareCalls = 0;

  @override
  Future<List<Place>> getPlaces() async => [
        for (var i = 0; i < 100; i++)
          Place(
            id: 'market_$i',
            name: 'Agora Market $i',
            category: 'Market',
            latitude: 14.5 + i * 0.001,
            longitude: 121.0,
            source: 'Local dataset',
            lastVerified: '2026-01-01',
            isSample: false,
          ),
        const Place(
          id: 'place_bgc_market_market',
          name: 'BGC/Market Market',
          category: 'Bus Stop',
          latitude: 14.548678,
          longitude: 121.056457,
          source: 'BiyaheLink / OSM',
          lastVerified: '2026-11-25',
          isSample: false,
        ),
      ];

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async {
    fixedFareCalls++;
    return null;
  }
}

class _FakeThoughtAssistantService implements AssistantService {
  const _FakeThoughtAssistantService({this.options = const []});

  final List<TripPlanOption> options;

  @override
  Future<AssistantReply> ask(
    String question, {
    void Function(String thought)? onThought,
  }) async {
    onThought?.call('Searching local transit records...');
    onThought?.call('Found 1 route option(s)');
    return AssistantReply(
      text: 'Take BGC Bus to Market! Market!.',
      citations: const ['Place: BGC/Market Market'],
      thoughts: const [
        'Searching local transit records...',
        'Found 1 route option(s)',
      ],
      suggestedOptions: options,
    );
  }
}
