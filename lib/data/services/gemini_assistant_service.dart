import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';
import '../../domain/services/assistant_service.dart';
import '../../domain/services/assistant_tools.dart';
import '../../domain/services/trip_planner_service.dart';

class _GroundingSearchResult {
  const _GroundingSearchResult({
    required this.recordsContext,
    required this.citations,
    this.placeCount = 0,
    this.routeCount = 0,
    this.zoneCount = 0,
  });

  final String recordsContext;
  final List<String> citations;
  final int placeCount;
  final int routeCount;
  final int zoneCount;

  bool get isEmpty => recordsContext.trim().isEmpty || citations.isEmpty;
}

/// Grounded Gemini assistant service for SakaySaan.
///
/// 1. Searches local SQLite transit data (`places`, `jeepney_routes`,
///    `route_stops`, `tricycle_zones`, `fixed_fares`, `fare_rules`,
///    `travel_time_rules`, `fare_history`) for records matching the question.
/// 2. If no records match, does NOT call Gemini and replies that there is no
///    data for that trip.
/// 3. Otherwise sends ONLY the matching records + strict grounding system
///    prompt to Gemini (`gemini-3.5-flash-lite` by default).
class GeminiAssistantService implements AssistantService {
  GeminiAssistantService({
    required this.repository,
    this.toolbox,
    this.readCommutePreferences,
    this.readPassengerType,
    http.Client? httpClient,
    String? apiKey,
    String? model,
    this.requestTimeout = const Duration(seconds: 35),
  }) : _httpClient = httpClient ?? http.Client(),
       _apiKey = apiKey ?? const String.fromEnvironment('GEMINI_API_KEY'),
       model = (model != null && model.trim().isNotEmpty)
           ? model.trim()
           : (_envModel.trim().isNotEmpty ? _envModel.trim() : defaultModel);

  static const String defaultModel = 'gemini-3.5-flash-lite';
  static const String _envModel = String.fromEnvironment(
    'GEMINI_MODEL',
    defaultValue: defaultModel,
  );
  static const String noDataReply =
      'There is no data for that trip in the local transit records.';

  static const String systemInstruction =
      'You are SakaySaan AI, a local Philippine commute assistant. '
      'Answer only from the provided records and tool results (get_user_location, search_place, plan_trip, load_trip_on_map). '
      'If the records and tool results do not contain the answer, say there is no data for that trip. '
      'Never suggest a route, fare, or time that is not in the records or tool results. '
      'When the user wants to go, commute, route, or navigate somewhere: '
      '1) If no starting point is given, call get_user_location first to get the user\'s current coordinates. '
      '2) If a place is missing coordinates or has multiple stop/terminal variations (for example "Market Market", "Market Market Transport Hub", or "Market Market NB/Staffhouse"), call search_place to inspect the matches. '
      '3) Call plan_trip with origin and destination coordinates to find valid route options and fares. If search_place returned multiple stop variations, try plan_trip on the top distinct variations so all connecting options are covered. '
      '4) All route options returned by plan_trip (up to 5) automatically appear as interactive Preview on map cards below your reply so the user can compare and tap any route to view it on the map; also call load_trip_on_map when the user asks to immediately show/navigate a route or pick one clear option. '
      '5) Always respect the USER_PERSONALIZATION settings when provided (maximum budget, walking threshold, preferred transport modes, discounted fare, and money-vs-speed priority). '
      '6) Follow vehicle boarding rules strictly: '
      'Stop-based vehicles (Bus, UV Express/Share Taxi, Ferry, Motorboat, Light Rail, Subway, Railway, Train, Tricycle, Van, and P2P routes) board and alight ONLY at defined stops, stations, terminals, or ports—never tell commuters to hail or drop off at arbitrary coordinates along the polyline. '
      'Flexible-route vehicles (Jeepneys, excluding P2P) may board or alight along permitted passing road/highway corridors near their destination or origin. '
      '7) Avoid recommending long walks (around 30+ minutes or over 1.2 km): prefer multi-route stitched rides, transfers at connecting stops, or tricycle feeders returned by plan_trip. '
      '8) Present at most 5 route options (prioritizing options matching the user\'s preferred transport modes first) concisely so the user can preview and pick among possible routes. '
      'Keep answers concise, factual, and cite the route codes or stops used.';

  static const Set<String> _stopWords = {
    'a', 'an', 'the', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'from',
    'for', 'of', 'with', 'by', 'as', 'is', 'are', 'was', 'were', 'be', 'been',
    'what', 'which', 'who', 'whom', 'where', 'when', 'why', 'how', 'much',
    'many', 'can', 'could', 'would', 'should', 'will', 'do', 'does', 'did',
    'i', 'me', 'my', 'we', 'our', 'you', 'your', 'it', 'its', 'this', 'that',
    'these', 'those', 'there', 'here', 'tell', 'show', 'find', 'get', 'give',
    'take', 'go', 'going', 'travel', 'commute', 'ride', 'way', 'route',
    'trip', 'trips', 'place', 'places', 'stop', 'stops', 'please', 'need',
    'want', 'cost', 'price', 'pay', 'between', 'via', 'about', 'around', 'near',
    'any', 'all', 'if', 'into', 'onto',
    'navigate', 'navigation', 'directions', 'direction', 'bring', 'guide',
    'lead', 'map', 'commuting',
  };

  static const Set<String> _fareAndModeKeywords = {
    'fare', 'fares', 'discount', 'discounted', 'student', 'senior', 'pwd',
    'regular', 'jeepney', 'jeep', 'jeepneys', 'tricycle', 'trike', 'tricycles',
    'toda', 'zone', 'zones', 'rate', 'rates', 'minimum', 'base', 'history',
    'change', 'changes', 'announcement', 'announcements', 'speed', 'time',
    'duration', 'eta', 'minutes', 'minute', 'hour', 'hours', 'km', 'distance',
  };

  final TransitRepository repository;
  final AssistantToolbox? toolbox;
  final CommutePreferences Function()? readCommutePreferences;
  final PassengerType Function()? readPassengerType;
  final http.Client _httpClient;
  final String _apiKey;
  final String model;
  final Duration requestTimeout;

  static bool _supportsThinkingConfig(String modelName) {
    final lower = modelName.toLowerCase();
    return lower.contains('gemini-2.5') || lower.contains('gemini-3');
  }

  static String _summarizeToolStart(
    String name,
    Map<String, dynamic> args,
  ) {
    switch (name) {
      case 'get_user_location':
        return 'Checking your current GPS location...';
      case 'search_place':
        final query = args['query']?.toString().trim() ?? '';
        return 'Searching place: "$query"...';
      case 'plan_trip':
        final origin = args['origin_name']?.toString().trim();
        final dest = args['destination_name']?.toString().trim();
        final oLabel = (origin != null && origin.isNotEmpty) ? origin : 'Origin';
        final dLabel =
            (dest != null && dest.isNotEmpty) ? dest : 'Destination';
        return 'Planning trip: $oLabel \u2192 $dLabel...';
      case 'load_trip_on_map':
        final optId = args['option_id']?.toString().trim() ?? '';
        return optId.isNotEmpty
            ? 'Loading option $optId onto the map...'
            : 'Loading trip onto the map...';
      default:
        return 'Running $name...';
    }
  }

  static String _summarizeToolResult(
    String name,
    AssistantToolResult result,
  ) {
    if (!result.success) {
      final err = result.errorMessage?.trim();
      final detail = (err != null && err.isNotEmpty) ? err : 'no results';
      return switch (name) {
        'get_user_location' => 'Location unavailable: $detail',
        'search_place' => 'No place matches found: $detail',
        'plan_trip' => 'No route found: $detail',
        'load_trip_on_map' => 'Could not load route: $detail',
        _ => '$name failed: $detail',
      };
    }

    switch (name) {
      case 'get_user_location':
        final lat = (result.data['latitude'] as num?)?.toDouble();
        final lng = (result.data['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          return 'Location: ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
        }
        return 'Got user GPS location';
      case 'search_place':
        final matches = result.data['matches'];
        if (matches is List && matches.isNotEmpty) {
          final names = matches
              .take(3)
              .map((m) => (m is Map ? m['name']?.toString() : null) ?? '')
              .where((s) => s.isNotEmpty)
              .join(', ');
          return 'Found ${matches.length} place match(es)${names.isNotEmpty ? ': $names' : ''}';
        }
        return 'Found place match';
      case 'plan_trip':
        final opts = result.data['options'];
        final count = opts is List ? opts.length : 0;
        return 'Found $count route option(s)';
      case 'load_trip_on_map':
        return 'Route loaded onto map';
      default:
        return 'Completed $name';
    }
  }

  @override
  Future<AssistantReply> ask(
    String question, {
    void Function(String thought)? onThought,
  }) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty) {
      return const AssistantReply(text: noDataReply);
    }

    final thoughts = <String>[];
    void recordThought(String text) {
      final clean = text.trim();
      if (clean.isEmpty) return;
      thoughts.add(clean);
      onThought?.call(clean);
    }

    List<String> currentThoughts() => List<String>.unmodifiable(thoughts);

    recordThought('Searching local transit records...');
    var grounding = await _searchMatchingRecords(trimmed);
    if (grounding.isEmpty && toolbox != null) {
      recordThought('Checking place search fallback...');
      grounding = await _searchToolFallbackRecords(trimmed);
    }
    if (grounding.isEmpty) {
      recordThought('No matching local places or routes found.');
      return AssistantReply(
        text: noDataReply,
        citations: const [],
        thoughts: currentThoughts(),
      );
    }

    if (grounding.placeCount > 0 ||
        grounding.routeCount > 0 ||
        grounding.zoneCount > 0) {
      recordThought(
        'Matched ${grounding.placeCount} place(s), '
        '${grounding.routeCount} route(s), '
        '${grounding.zoneCount} tricycle zone(s)',
      );
    }

    final trimmedKey = _apiKey.trim();
    if (trimmedKey.isEmpty) {
      return AssistantReply(
        text:
            'GEMINI_API_KEY is not configured. Add GEMINI_API_KEY to .env.json '
            'and run with --dart-define-from-file=.env.json to ask the AI assistant.',
        citations: grounding.citations,
        thoughts: currentThoughts(),
      );
    }

    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$model:generateContent',
    );

    final personalizationBuffer = StringBuffer();
    final prefs =
        readCommutePreferences?.call() ??
        toolbox?.readCommutePreferences?.call();
    final passenger =
        readPassengerType?.call() ?? toolbox?.readPassengerType?.call();
    if (prefs != null || passenger == PassengerType.discounted) {
      personalizationBuffer.writeln('USER_PERSONALIZATION:');
      if (passenger == PassengerType.discounted) {
        personalizationBuffer.writeln('- passenger_type=Discounted (20%)');
      }
      if (prefs?.maxBudgetPhp != null) {
        personalizationBuffer.writeln(
          '- max_budget_php=PHP ${prefs!.maxBudgetPhp!.toStringAsFixed(2)}',
        );
      }
      if (prefs != null && prefs.preferredModes.isNotEmpty) {
        personalizationBuffer.writeln(
          '- preferred_modes=${prefs.preferredModes.map((m) => m.label).join(', ')}',
        );
      }
      if (prefs != null) {
        personalizationBuffer.writeln(
          '- money_vs_speed_priority=${prefs.preferenceLabel} (ratio=${prefs.moneyVsSpeedRatio.toStringAsFixed(2)})',
        );
        personalizationBuffer.writeln(
          '- walking_threshold=${prefs.maxWalkingKm.toStringAsFixed(1)} km (~${prefs.maxWalkingMinutes} min max walk)',
        );
      }
    }

    final contents = <Map<String, dynamic>>[
      {
        'role': 'user',
        'parts': [
          {
            'text':
                'User question: $trimmed\n\n'
                '${personalizationBuffer.isNotEmpty ? '${personalizationBuffer.toString()}\n' : ''}'
                'Matching SQLite transit records (ONLY source of truth):\n'
                '${grounding.recordsContext}',
          },
        ],
      },
    ];

    final allCitations = <String>{...grounding.citations};
    final suggestedOptions = <TripPlanOption>[];
    final seenOptionKeys = <String>{};
    var includeThoughts = _supportsThinkingConfig(model);

    try {
      const maxToolRounds = 6;
      for (var round = 0; round <= maxToolRounds; round++) {
        recordThought('Thinking (step ${round + 1})...');
        http.Response response;
        while (true) {
          final body = <String, dynamic>{
            'system_instruction': {
              'parts': [
                {'text': systemInstruction},
              ],
            },
            'contents': contents,
            'generationConfig': {
              'temperature': 0.1,
              if (includeThoughts)
                'thinkingConfig': {'includeThoughts': true},
            },
            if (toolbox != null)
              'tools': [
                {
                  'functionDeclarations':
                      AssistantToolbox.geminiFunctionDeclarations,
                },
              ],
          };

          response = await _httpClient
              .post(
                uri,
                headers: {
                  'Content-Type': 'application/json',
                  'x-goog-api-key': trimmedKey,
                },
                body: jsonEncode(body),
              )
              .timeout(requestTimeout);

          if (response.statusCode == 400 && includeThoughts) {
            includeThoughts = false;
            continue;
          }
          break;
        }

        if (response.statusCode == 429) {
          return AssistantReply(
            text: 'AI assistant rate limit reached (HTTP 429). Please try again shortly.',
            citations: allCitations.toList(),
            thoughts: currentThoughts(),
          );
        }

        if (response.statusCode != 200) {
          return AssistantReply(
            text:
                'AI assistant unavailable right now (HTTP ${response.statusCode}).',
            citations: allCitations.toList(),
            thoughts: currentThoughts(),
          );
        }

        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        final candidates = decoded['candidates'];
        if (candidates is! List || candidates.isEmpty) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        final firstCandidate = candidates.first;
        if (firstCandidate is! Map<String, dynamic>) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        final content = firstCandidate['content'];
        if (content is! Map<String, dynamic>) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        final parts = content['parts'];
        if (parts is! List || parts.isEmpty) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        final functionCalls = <Map<String, dynamic>>[];
        final textBuffer = StringBuffer();

        for (final part in parts) {
          if (part is! Map<String, dynamic>) continue;
          final fc = part['functionCall'];
          if (fc is Map<String, dynamic>) {
            functionCalls.add(fc);
          }
          final text = part['text'];
          if (text is String && text.trim().isNotEmpty) {
            if (part['thought'] == true) {
              recordThought(text.trim());
            } else {
              if (textBuffer.isNotEmpty) textBuffer.writeln();
              textBuffer.write(text.trim());
            }
          }
        }

        if (functionCalls.isNotEmpty && toolbox != null && round < maxToolRounds) {
          contents.add({'role': 'model', 'parts': parts});
          final responseParts = <Map<String, dynamic>>[];
          for (final fc in functionCalls) {
            final name = fc['name']?.toString() ?? '';
            final rawArgs = fc['args'];
            final args = rawArgs is Map<String, dynamic>
                ? rawArgs
                : const <String, dynamic>{};
            recordThought(_summarizeToolStart(name, args));
            final toolResult = await toolbox!.execute(
              AssistantToolCall(name: name, arguments: args),
            );
            recordThought(_summarizeToolResult(name, toolResult));
            if (name == 'plan_trip' && toolResult.success) {
              final rawOpts = toolResult.data['options'];
              if (rawOpts is List) {
                for (final item in rawOpts) {
                  if (suggestedOptions.length >= 5) break;
                  if (item is! Map<String, dynamic>) continue;
                  final optId = item['option_id']?.toString() ?? '';
                  final resolved =
                      (optId.isNotEmpty
                          ? toolbox!.getCachedOption(optId)
                          : null) ??
                      TripPlanOption.fromJson(item);
                  final routeCodes = resolved.legs
                      .where((l) => l.jeepneyRoute != null)
                      .map((l) => l.jeepneyRoute!.code)
                      .join('>');
                  final dedupeKey =
                      '${resolved.destinationName.toLowerCase()}|$routeCodes|'
                      '${resolved.totalDistanceKm.toStringAsFixed(1)}';
                  if (seenOptionKeys.add(dedupeKey)) {
                    suggestedOptions.add(resolved);
                  }
                }
              }
            }
            allCitations.addAll(toolResult.citations);
            final callId = fc['id'];
            responseParts.add({
              'functionResponse': {
                'id': ?callId,
                'name': name,
                'response': toolResult.toJson(),
              },
            });
          }
          contents.add({'role': 'user', 'parts': responseParts});
          continue;
        }

        final replyText = textBuffer.toString().trim();
        if (replyText.isEmpty) {
          return AssistantReply(text: noDataReply, thoughts: currentThoughts());
        }

        return AssistantReply(
          text: replyText,
          citations: allCitations.toList(),
          thoughts: currentThoughts(),
          suggestedOptions: List<TripPlanOption>.unmodifiable(suggestedOptions),
        );
      }

      return AssistantReply(text: noDataReply, thoughts: currentThoughts());
    } on SocketException {
      return AssistantReply(
        text: 'No internet connection. Connect online to ask SakaySaan AI.',
        citations: allCitations.toList(),
        thoughts: currentThoughts(),
      );
    } on TimeoutException {
      return AssistantReply(
        text: 'AI assistant request timed out. Please try again.',
        citations: allCitations.toList(),
        thoughts: currentThoughts(),
      );
    } on http.ClientException {
      return AssistantReply(
        text: 'Network error while contacting AI assistant.',
        citations: allCitations.toList(),
        thoughts: currentThoughts(),
      );
    } on FormatException {
      return AssistantReply(text: noDataReply, thoughts: currentThoughts());
    }
  }

  Future<_GroundingSearchResult> _searchMatchingRecords(String query) async {
    final normalized = query.toLowerCase();
    final tokens = normalized
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2 && !_stopWords.contains(t))
        .toList();

    if (tokens.isEmpty) {
      return const _GroundingSearchResult(recordsContext: '', citations: []);
    }

    final entityTokens = tokens
        .where((t) => !_fareAndModeKeywords.contains(t))
        .toList();
    final wantsJeepney =
        tokens.any((t) => t == 'jeepney' || t == 'jeep' || t == 'jeepneys');
    final wantsTricycle =
        tokens.any((t) => t == 'tricycle' || t == 'trike' || t == 'tricycles' || t == 'toda');
    final wantsFareOrTime = tokens.any(
      (t) =>
          t == 'fare' ||
          t == 'fares' ||
          t == 'discount' ||
          t == 'discounted' ||
          t == 'student' ||
          t == 'senior' ||
          t == 'pwd' ||
          t == 'rate' ||
          t == 'rates' ||
          t == 'minimum' ||
          t == 'base' ||
          t == 'history' ||
          t == 'time' ||
          t == 'duration' ||
          t == 'speed' ||
          t == 'eta' ||
          t == 'minutes' ||
          t == 'minute',
    );

    bool matchesFields(List<String?> fields) {
      final combined = fields
          .whereType<String>()
          .map((f) => f.toLowerCase())
          .join(' ');
      if (combined.trim().isEmpty) return false;
      if (combined.contains(normalized)) return true;
      for (final token in entityTokens) {
        if (combined.contains(token)) return true;
      }
      return false;
    }

    int scorePlace(Place place) {
      final nameLower = place.name.toLowerCase();
      final catLower = (place.category ?? '').toLowerCase();
      if (entityTokens.isEmpty) {
        return nameLower.contains(normalized) ? 50 : 10;
      }
      var score = 0;
      final phraseQuery = entityTokens.join(' ');
      if (phraseQuery.isNotEmpty) {
        if (nameLower == phraseQuery) {
          score += 200;
        } else if (nameLower.startsWith(phraseQuery)) {
          score += 120;
        } else if (nameLower.contains(phraseQuery)) {
          score += 80;
        }
      }
      var matchedNameTokens = 0;
      for (final t in entityTokens) {
        if (nameLower.contains(t)) {
          matchedNameTokens++;
          score += 30;
        } else if (catLower.contains(t)) {
          score += 5;
        }
      }
      if (matchedNameTokens == entityTokens.length) {
        score += 100;
      }
      return score;
    }

    int scoreRoute(JeepneyRoute route) {
      if (entityTokens.isEmpty) return 10;
      final primary =
          '${route.code} ${route.name} ${route.origin} ${route.destination}'
              .toLowerCase();
      final notesLower = (route.notes ?? '').toLowerCase();
      var score = 0;
      var matchedTokens = 0;
      for (final t in entityTokens) {
        if (primary.contains(t)) {
          matchedTokens++;
          score += 25;
        } else if (notesLower.contains(t)) {
          score += 5;
        }
      }
      if (matchedTokens == entityTokens.length) {
        score += 80;
      }
      return score;
    }

    final places = await repository.getPlaces();
    final scoredPlaces = <({Place place, int score})>[];
    for (final p in places) {
      if (matchesFields([p.name, p.category])) {
        scoredPlaces.add((place: p, score: scorePlace(p)));
      }
    }
    scoredPlaces.sort((a, b) => b.score.compareTo(a.score));
    final matchedPlaces = [for (final e in scoredPlaces) e.place];
    final topPlaces = matchedPlaces.take(10).toList();

    final allRoutes = await repository.getJeepneyRoutes();
    final scoredRoutes = <({JeepneyRoute route, int score})>[];
    final matchedStopsByRouteId = <String, List<RouteStop>>{};
    final inspectAllStopsForText = allRoutes.length <= 50;

    for (final route in allRoutes) {
      final modeToken = route.mode.label.toLowerCase();
      final routeMatched =
          matchesFields([
            route.code,
            route.name,
            route.origin,
            route.destination,
            route.notes,
          ]) ||
          (entityTokens.isEmpty &&
              (wantsJeepney || tokens.any((t) => modeToken.contains(t))));

      if (routeMatched) {
        scoredRoutes.add((route: route, score: scoreRoute(route)));
      } else if (inspectAllStopsForText) {
        final stops = await repository.getRouteStops(route.id);
        final stopMatches = <RouteStop>[
          for (final stop in stops)
            if (matchesFields([stop.stopName])) stop,
        ];
        if (stopMatches.isNotEmpty) {
          scoredRoutes.add((route: route, score: 15));
          matchedStopsByRouteId[route.id] = stopMatches;
        }
      }
    }
    scoredRoutes.sort((a, b) => b.score.compareTo(a.score));
    final matchedRoutes = [for (final e in scoredRoutes) e.route];
    final topRoutes = matchedRoutes.take(8).toList();

    final missingStopRouteIds = [
      for (final route in topRoutes)
        if (!matchedStopsByRouteId.containsKey(route.id)) route.id,
    ];
    if (missingStopRouteIds.isNotEmpty) {
      final batchedStops = await repository.getRouteStopsBatch(
        missingStopRouteIds,
      );
      matchedStopsByRouteId.addAll(batchedStops);
    }

    final allZones = await repository.getTricycleZones();
    final matchedZones = <TricycleZone>[];
    final matchedZonePlaces = <String, List<Place>>{};

    for (final zone in allZones) {
      final zonePlaces = await repository.getPlacesForTricycleZone(zone.id);
      final zonePlaceHit = zonePlaces.any(
        (p) =>
            topPlaces.any((mp) => mp.id == p.id) ||
            matchesFields([p.name, p.category]),
      );
      final zoneMatched =
          matchesFields([zone.name, zone.description, zone.boundaryNotes]) ||
          zonePlaceHit ||
          (entityTokens.isEmpty && wantsTricycle);

      if (zoneMatched) {
        matchedZones.add(zone);
        if (zonePlaces.isNotEmpty) {
          matchedZonePlaces[zone.id] = zonePlaces;
        }
      }
    }

    // If the user named specific places/locations outside generic fare/mode terms
    // and nothing in places, routes, stops, or zones matched, refuse immediately
    // rather than leaking generic fare rules for an unknown trip.
    final hasGeographicOrTransitMatch =
        topPlaces.isNotEmpty ||
        topRoutes.isNotEmpty ||
        matchedZones.isNotEmpty;

    if (entityTokens.isNotEmpty && !hasGeographicOrTransitMatch) {
      return const _GroundingSearchResult(recordsContext: '', citations: []);
    }

    final matchedFixedFares = topPlaces.length >= 2
        ? await repository.getFixedFaresForPlaceIds(
            topPlaces.map((p) => p.id),
          )
        : const <FixedFare>[];

    final matchedFareRules = <FareRule>[];
    final matchedTravelTimeRules = <TravelTimeRule>[];
    final modesToInclude = <TransportMode>{};
    for (final route in topRoutes) {
      modesToInclude.add(route.mode);
    }
    for (final mode in TransportMode.values) {
      final labelTokens = mode.label.toLowerCase().split(' ');
      if (tokens.any(
        (t) => t == mode.value || labelTokens.contains(t),
      )) {
        modesToInclude.add(mode);
      }
    }
    if (wantsJeepney ||
        (entityTokens.isEmpty && wantsFareOrTime && !wantsTricycle)) {
      modesToInclude.add(TransportMode.jeepney);
    }
    if (wantsTricycle ||
        matchedZones.isNotEmpty ||
        (entityTokens.isEmpty && wantsFareOrTime && !wantsJeepney)) {
      modesToInclude.add(TransportMode.tricycle);
    }

    for (final mode in modesToInclude) {
      final r = await repository.getActiveFareRule(mode);
      if (r != null) matchedFareRules.add(r);
      final tt = await repository.getTravelTimeRule(mode);
      if (tt != null) matchedTravelTimeRules.add(tt);
    }

    final matchedHistory = <FareHistoryItem>[];
    final history = await repository.getFareHistoryNewestFirst();
    for (final item in history) {
      if (matchesFields([item.announcementText, item.mode.label]) ||
          (tokens.contains('history') &&
              ((!wantsJeepney && !wantsTricycle) ||
                  (wantsJeepney && item.mode == TransportMode.jeepney) ||
                  (wantsTricycle && item.mode == TransportMode.tricycle)))) {
        matchedHistory.add(item);
      }
    }

    final citations = <String>[];
    final buffer = StringBuffer();

    if (topPlaces.isNotEmpty) {
      buffer.writeln('PLACES:');
      for (final p in topPlaces) {
        final coords = p.hasCoordinates
            ? '${p.latitude!.toStringAsFixed(5)}, ${p.longitude!.toStringAsFixed(5)}'
            : 'no coordinates';
        buffer.writeln(
          '- id=${p.id} | name=${p.name} | category=${p.category ?? 'none'} | '
          'coords=$coords | source=${p.source} | last_verified=${p.lastVerified}',
        );
        citations.add('Place: ${p.name}');
      }
    }

    if (topRoutes.isNotEmpty) {
      buffer.writeln('TRANSIT_ROUTES:');
      for (final r in topRoutes) {
        final boardingBasis = r.mode.isFlexibleCorridor
            ? 'flexible_corridor'
            : 'stop_based';
        buffer.writeln(
          '- id=${r.id} | code=${r.code} | name=${r.name} | '
          'mode=${r.mode.label} | boarding_basis=$boardingBasis | '
          'origin=${r.origin} | destination=${r.destination} | '
          'notes=${r.notes ?? 'none'} | source=${r.source} | '
          'last_verified=${r.lastVerified}',
        );
        final citationPrefix = r.mode == TransportMode.jeepney
            ? 'Jeepney Route'
            : '${r.mode.label} Route';
        citations.add('$citationPrefix: ${r.code} (${r.name})');
        final stops = matchedStopsByRouteId[r.id] ?? const <RouteStop>[];
        if (stops.isNotEmpty) {
          final List<RouteStop> sampledStops;
          if (stops.length <= 15) {
            sampledStops = stops;
          } else {
            final pickedIdx = <int>{0, stops.length - 1};
            for (var i = 0; i < stops.length; i++) {
              if (entityTokens.isNotEmpty &&
                  matchesFields([stops[i].stopName])) {
                pickedIdx.add(i);
                if (pickedIdx.length >= 15) break;
              }
            }
            if (pickedIdx.length < 15) {
              final slots = 15 - pickedIdx.length;
              for (var k = 1; k <= slots; k++) {
                final idx = ((k * (stops.length - 1)) / (slots + 1)).round();
                pickedIdx.add(idx);
              }
            }
            final sortedIdx = pickedIdx.toList()..sort();
            sampledStops = [for (final i in sortedIdx) stops[i]];
          }
          buffer.writeln(
            '  STOPS (${sampledStops.length} of ${stops.length}):',
          );
          for (final s in sampledStops) {
            final stopCoords = s.hasCoordinates
                ? '${s.latitude!.toStringAsFixed(5)}, ${s.longitude!.toStringAsFixed(5)}'
                : 'no coordinates';
            buffer.writeln(
              '  * order=${s.stopOrder} | name=${s.stopName} | coords=$stopCoords',
            );
            if (entityTokens.isNotEmpty && matchesFields([s.stopName])) {
              citations.add('Route Stop: ${s.stopName}');
            }
          }
        }
      }
    }

    if (matchedZones.isNotEmpty) {
      buffer.writeln('TRICYCLE_ZONES:');
      for (final z in matchedZones.take(8)) {
        buffer.writeln(
          '- id=${z.id} | name=${z.name} | description=${z.description ?? 'none'} | '
          'boundary_notes=${z.boundaryNotes ?? 'none'} | source=${z.source} | '
          'last_verified=${z.lastVerified}',
        );
        citations.add('Tricycle Zone: ${z.name}');
        final zp = matchedZonePlaces[z.id];
        if (zp != null && zp.isNotEmpty) {
          buffer.writeln(
            '  SERVED_PLACES: ${zp.map((p) => p.name).join(', ')}',
          );
        }
      }
    }

    if (matchedFixedFares.isNotEmpty) {
      buffer.writeln('FIXED_FARES:');
      for (final ff in matchedFixedFares) {
        buffer.writeln(
          '- mode=${ff.mode.label} | origin_id=${ff.originPlaceId} | '
          'dest_id=${ff.destinationPlaceId} | fare_php=${ff.fare.toStringAsFixed(2)} | '
          'source=${ff.source} | last_verified=${ff.lastVerified}',
        );
        citations.add(
          'Fixed Fare: ${ff.mode.label} PHP ${ff.fare.toStringAsFixed(2)}',
        );
      }
    }

    if (matchedFareRules.isNotEmpty) {
      buffer.writeln('FARE_RULES:');
      for (final fr in matchedFareRules) {
        buffer.writeln(
          '- mode=${fr.mode.label} | type=${fr.fareType.value} | '
          'base_fare_php=${fr.baseFare.toStringAsFixed(2)} | '
          'base_distance_km=${fr.baseDistanceKm ?? 'n/a'} | '
          'per_additional_km_php=${fr.perAdditionalKm ?? 'n/a'} | '
          'discount_pct=${fr.discountPct ?? 'none'} | '
          'effective_date=${fr.effectiveDate} | source=${fr.source}',
        );
        citations.add(
          'Fare Rule: ${fr.mode.label} (PHP ${fr.baseFare.toStringAsFixed(2)})',
        );
      }
    }

    if (matchedTravelTimeRules.isNotEmpty) {
      buffer.writeln('TRAVEL_TIME_RULES:');
      for (final tt in matchedTravelTimeRules) {
        buffer.writeln(
          '- mode=${tt.mode.label} | avg_speed_kmh=${tt.avgSpeedKmh} | '
          'notes=${tt.notes ?? 'none'} | source=${tt.source}',
        );
        citations.add(
          'Travel Time Rule: ${tt.mode.label} (${tt.avgSpeedKmh} km/h)',
        );
      }
    }

    if (matchedHistory.isNotEmpty) {
      buffer.writeln('FARE_HISTORY:');
      for (final item in matchedHistory.take(5)) {
        buffer.writeln(
          '- mode=${item.mode.label} | effective=${item.effectiveDate} | '
          'old=${item.oldFare ?? 'n/a'} | new=${item.newFare ?? 'n/a'} | '
          'announcement=${item.announcementText} | source=${item.source}',
        );
        citations.add('Fare History: ${item.mode.label} (${item.effectiveDate})');
      }
    }

    return _GroundingSearchResult(
      recordsContext: buffer.toString().trim(),
      citations: citations.toSet().toList(),
      placeCount: topPlaces.length,
      routeCount: topRoutes.length,
      zoneCount: matchedZones.length,
    );
  }

  /// Default tool-backed fallback when a place does not exist in local SQLite:
  /// extracts location phrase(s) from [query] and resolves them via `search_place`.
  /// Still returns empty when `search_place` finds nothing so Gemini is never called
  /// with empty context.
  Future<_GroundingSearchResult> _searchToolFallbackRecords(String query) async {
    final activeToolbox = toolbox;
    if (activeToolbox == null) {
      return const _GroundingSearchResult(recordsContext: '', citations: []);
    }

    final queriesToResolve = <String>[];
    final fromToMatch = RegExp(
      r'\bfrom\s+(.+?)\s+to\s+(.+)',
      caseSensitive: false,
    ).firstMatch(query);

    if (fromToMatch != null) {
      final originQuery = _cleanPlacePhrase(fromToMatch.group(1) ?? '');
      final destQuery = _cleanPlacePhrase(fromToMatch.group(2) ?? '');
      if (originQuery.isNotEmpty) queriesToResolve.add(originQuery);
      if (destQuery.isNotEmpty) queriesToResolve.add(destQuery);
    }

    if (queriesToResolve.isEmpty) {
      final singlePhrase = _cleanPlacePhrase(query);
      if (singlePhrase.isNotEmpty) {
        queriesToResolve.add(singlePhrase);
      }
    }

    if (queriesToResolve.isEmpty) {
      return const _GroundingSearchResult(recordsContext: '', citations: []);
    }

    final focusPoint = activeToolbox.readUserCoordinate?.call();
    final buffer = StringBuffer();
    final citations = <String>{};
    var matchedAny = false;

    for (final q in queriesToResolve) {
      final toolResult = await activeToolbox.searchPlace(
        query: q,
        focusPoint: focusPoint,
        limit: 5,
      );
      if (!toolResult.success) continue;
      final matches = toolResult.data['matches'];
      if (matches is! List || matches.isEmpty) continue;

      matchedAny = true;
      buffer.writeln('TOOL_SEARCH_PLACE_RESULTS (query="$q"):');
      for (final item in matches) {
        if (item is! Map<String, dynamic>) continue;
        final name = item['name']?.toString() ?? q;
        final lat = item['latitude'];
        final lng = item['longitude'];
        final cat = item['category']?.toString();
        final src = item['source']?.toString() ?? 'OpenRouteService';
        buffer.writeln(
          '- name=$name | lat=$lat | lng=$lng'
          '${cat != null ? ' | category=$cat' : ''} | source=$src',
        );
      }
      citations.addAll(toolResult.citations);
    }

    if (!matchedAny) {
      return const _GroundingSearchResult(recordsContext: '', citations: []);
    }

    if (focusPoint != null) {
      buffer.writeln(
        'USER_CURRENT_GPS: lat=${focusPoint.latitude.toStringAsFixed(5)}, '
        'lng=${focusPoint.longitude.toStringAsFixed(5)}',
      );
    }

    return _GroundingSearchResult(
      recordsContext: buffer.toString().trim(),
      citations: citations.toList(),
    );
  }

  static String _cleanPlacePhrase(String raw) {
    final tokens = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), ' ')
        .split(RegExp(r'\s+'))
        .where(
          (t) =>
              t.length >= 2 &&
              !_stopWords.contains(t) &&
              !_fareAndModeKeywords.contains(t),
        )
        .toList();
    return tokens.join(' ').trim();
  }
}
