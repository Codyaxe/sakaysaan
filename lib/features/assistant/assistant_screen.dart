import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../explore/explore_providers.dart';
import 'assistant_providers.dart';
import 'assistant_route_preview_cards.dart';
import 'assistant_thoughts_panel.dart';
import 'formatted_chat_text.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _inputController.text;
    if (text.trim().isEmpty) return;
    _inputController.clear();
    await ref.read(assistantChatProvider.notifier).sendMessage(text);
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(assistantChatProvider);
    final theme = Theme.of(context);

    return Column(
      children: [
        Expanded(
          child: ListView.separated(
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            itemCount: chatState.messages.length + (chatState.isSending ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              if (chatState.isSending && index == chatState.messages.length) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: AssistantThoughtsPanel(
                        thoughts: chatState.liveThoughts,
                        isLive: true,
                      ),
                    ),
                  ],
                );
              }

              final msg = chatState.messages[index];
              final align = msg.isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start;
              final bubbleColor = msg.isUser
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHigh;
              final textColor = msg.isUser
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurface;

              return Column(
                crossAxisAlignment: align,
                children: [
                  Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!msg.isUser && msg.thoughts.isNotEmpty) ...[
                          AssistantThoughtsPanel(
                            thoughts: msg.thoughts,
                            isLive: false,
                          ),
                          const SizedBox(height: 6),
                        ],
                        FormattedChatText(
                          msg.text,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: textColor,
                          ),
                        ),
                        if (!msg.isUser &&
                            msg.suggestedOptions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          AssistantRoutePreviewCards(
                            options: msg.suggestedOptions,
                            onPreview: (option) {
                              ref
                                  .read(exploreUiProvider.notifier)
                                  .loadPlannedTrip(option);
                              ref
                                  .read(selectedTabProvider.notifier)
                                  .setTab(0);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (chatState.isSending) const LinearProgressIndicator(),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      hintText: 'Ask SakaySaan Assistant...',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: chatState.isSending ? null : _submit,
                  icon: const Icon(Icons.send),
                  tooltip: 'Send',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
