import 'trip_planner_service.dart';

class AssistantReply {
  const AssistantReply({
    required this.text,
    this.citations = const [],
    this.thoughts = const [],
    this.suggestedOptions = const [],
  });

  final String text;
  final List<String> citations;
  final List<String> thoughts;
  final List<TripPlanOption> suggestedOptions;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.citations = const [],
    this.thoughts = const [],
    this.suggestedOptions = const [],
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final List<String> citations;
  final List<String> thoughts;
  final List<TripPlanOption> suggestedOptions;
}

abstract interface class AssistantService {
  Future<AssistantReply> ask(
    String question, {
    void Function(String thought)? onThought,
  });
}

class StubAssistantService implements AssistantService {
  const StubAssistantService();

  @override
  Future<AssistantReply> ask(
    String question, {
    void Function(String thought)? onThought,
  }) async {
    return const AssistantReply(
      text: 'Coming soon',
    );
  }
}
