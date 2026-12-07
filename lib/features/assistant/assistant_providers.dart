import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/services/assistant_service.dart';
import '../../domain/services/assistant_tools.dart';
import '../explore/explore_providers.dart';

class AssistantChatState {
  const AssistantChatState({
    this.messages = const [],
    this.isSending = false,
    this.liveThoughts = const [],
  });

  final List<ChatMessage> messages;
  final bool isSending;
  final List<String> liveThoughts;

  AssistantChatState copyWith({
    List<ChatMessage>? messages,
    bool? isSending,
    List<String>? liveThoughts,
  }) {
    return AssistantChatState(
      messages: messages ?? this.messages,
      isSending: isSending ?? this.isSending,
      liveThoughts: liveThoughts ?? this.liveThoughts,
    );
  }
}

class AssistantChatNotifier extends Notifier<AssistantChatState> {
  int _counter = 0;

  @override
  AssistantChatState build() {
    return AssistantChatState(
      messages: [
        ChatMessage(
          id: 'welcome',
          isUser: false,
          text:
              'Ask about routes, stops, terminals, or fares across jeepneys, buses, UV Express, rail, ferries, and tricycles—tailored to your budget and speed preferences.',
          timestamp: DateTime.now(),
        ),
      ],
    );
  }

  Future<void> sendMessage(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || state.isSending) return;

    final userMessage = ChatMessage(
      id: 'u_${++_counter}',
      isUser: true,
      text: trimmed,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, userMessage],
      isSending: true,
      liveThoughts: const [],
    );

    final service = ref.read(assistantServiceProvider);
    final reply = await service.ask(
      trimmed,
      onThought: (thought) {
        state = state.copyWith(
          liveThoughts: [...state.liveThoughts, thought],
        );
      },
    );

    final botMessage = ChatMessage(
      id: 'a_${++_counter}',
      isUser: false,
      text: reply.text,
      citations: reply.citations,
      thoughts: reply.thoughts,
      suggestedOptions: reply.suggestedOptions,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, botMessage],
      isSending: false,
      liveThoughts: const [],
    );
  }
}

final assistantChatProvider =
    NotifierProvider<AssistantChatNotifier, AssistantChatState>(
  AssistantChatNotifier.new,
);

final assistantToolboxProvider = Provider<AssistantToolbox>((ref) {
  return AssistantToolbox(
    repository: ref.watch(transitRepositoryProvider),
    geocodingService: ref.watch(geocodingServiceProvider),
    tripPlannerService: ref.watch(tripPlannerServiceProvider),
    readPassengerType: () => ref.read(passengerTypeProvider),
    readCommutePreferences: () => ref.read(commutePreferencesProvider),
    readUserCoordinate: () => ref.read(exploreUiProvider).userCoordinate,
    fetchUserLocation: () =>
        ref.read(exploreUiProvider.notifier).refreshUserLocation(),
    onLoadTripOnMap: (option) {
      ref.read(exploreUiProvider.notifier).loadPlannedTrip(option);
      ref.read(selectedTabProvider.notifier).setTab(0);
    },
  );
});
