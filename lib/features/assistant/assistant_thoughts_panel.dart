import 'package:flutter/material.dart';

/// Live and collapsible step/thought viewer shown inside SakaySaan AI bubbles.
class AssistantThoughtsPanel extends StatefulWidget {
  const AssistantThoughtsPanel({
    super.key,
    required this.thoughts,
    required this.isLive,
  });

  final List<String> thoughts;
  final bool isLive;

  @override
  State<AssistantThoughtsPanel> createState() =>
      _AssistantThoughtsPanelState();
}

class _AssistantThoughtsPanelState extends State<AssistantThoughtsPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mutedColor = theme.colorScheme.onSurfaceVariant;
    final thoughts = widget.thoughts;
    final stepWord = thoughts.length == 1 ? 'step' : 'steps';
    final title = widget.isLive
        ? 'Thinking...'
        : 'Thoughts (${thoughts.length} $stepWord)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: thoughts.isEmpty
              ? null
              : () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.isLive)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Icons.psychology_outlined,
                    size: 15,
                    color: mutedColor,
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: mutedColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (thoughts.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: mutedColor,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (widget.isLive && !_expanded) ...[
          const SizedBox(height: 4),
          Text(
            thoughts.isEmpty ? 'Starting...' : thoughts.last,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: mutedColor,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (_expanded && thoughts.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.6,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < thoughts.length; i++) ...[
                  if (i > 0) const SizedBox(height: 4),
                  Text(
                    '${i + 1}. ${thoughts[i]}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: mutedColor,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
