import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/services/assistant_service.dart';

class AssistantChatState {
  const AssistantChatState({
    this.messages = const [],
    this.isSending = false,
  });

  final List<ChatMessage> messages;
  final bool isSending;

  AssistantChatState copyWith({
    List<ChatMessage>? messages,
    bool? isSending,
  }) {
    return AssistantChatState(
      messages: messages ?? this.messages,
      isSending: isSending ?? this.isSending,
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
              'Ask about Lipa City jeepney routes, tricycle areas, or fares. '
              'AI assistant support is coming soon.',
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
    );

    final service = ref.read(assistantServiceProvider);
    final reply = await service.ask(trimmed);

    final botMessage = ChatMessage(
      id: 'a_${++_counter}',
      isUser: false,
      text: reply.text,
      citations: reply.citations,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, botMessage],
      isSending: false,
    );
  }
}

final assistantChatProvider =
    NotifierProvider<AssistantChatNotifier, AssistantChatState>(
  AssistantChatNotifier.new,
);
