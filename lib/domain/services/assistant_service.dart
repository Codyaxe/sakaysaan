class AssistantReply {
  const AssistantReply({
    required this.text,
    this.citations = const [],
  });

  final String text;
  final List<String> citations;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.citations = const [],
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final List<String> citations;
}

abstract interface class AssistantService {
  Future<AssistantReply> ask(String question);
}

class StubAssistantService implements AssistantService {
  const StubAssistantService();

  @override
  Future<AssistantReply> ask(String question) async {
    return const AssistantReply(
      text: 'Coming soon',
    );
  }
}
