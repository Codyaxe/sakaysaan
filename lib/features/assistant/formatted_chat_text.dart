import 'package:flutter/material.dart';

/// Renders AI and chat message text with Markdown headings (`#`–`######`),
/// bullet lists (`-`, `*`), horizontal rules (`---`), and inline `**bold**`,
/// `*italic*`, and `` `code` `` formatting.
class FormattedChatText extends StatelessWidget {
  const FormattedChatText(
    this.text, {
    super.key,
    this.style,
  });

  final String text;
  final TextStyle? style;

  static final RegExp _headingPattern = RegExp(r'^\s*(#{1,6})\s+(.+?)\s*#*$');
  static final RegExp _rulePattern = RegExp(r'^\s*(?:-{3,}|\*{3,}|_{3,})\s*$');
  static final RegExp _bulletPattern = RegExp(r'^\s*[-*•]\s+(.+)$');
  static final RegExp _inlinePattern = RegExp(
    r'\*\*(.+?)\*\*|`([^`]+?)`|\*(?!\*)(.+?)\*(?!\*)',
    dotAll: true,
  );

  static bool _hasBlockMarkdown(String raw) {
    final lines = raw.split('\n');
    if (lines.length > 1) return true;
    return _headingPattern.hasMatch(raw) ||
        _rulePattern.hasMatch(raw) ||
        _bulletPattern.hasMatch(raw);
  }

  static Widget _buildInlineText(String raw, TextStyle baseStyle) {
    final matches = _inlinePattern.allMatches(raw).toList(growable: false);
    if (matches.isEmpty) {
      return Text(raw, style: baseStyle);
    }

    final boldStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
    final italicStyle = baseStyle.copyWith(fontStyle: FontStyle.italic);
    final codeStyle = baseStyle.copyWith(
      fontFamily: 'monospace',
      fontSize: ((baseStyle.fontSize ?? 14.0) - 1.0).clamp(10.0, 24.0),
      backgroundColor: (baseStyle.color ?? Colors.black).withValues(alpha: 0.08),
    );

    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: raw.substring(cursor, match.start)));
      }
      final boldText = match.group(1);
      final codeText = match.group(2);
      final italicText = match.group(3);
      if (boldText != null && boldText.isNotEmpty) {
        spans.add(TextSpan(text: boldText, style: boldStyle));
      } else if (codeText != null && codeText.isNotEmpty) {
        spans.add(TextSpan(text: codeText, style: codeStyle));
      } else if (italicText != null && italicText.isNotEmpty) {
        spans.add(TextSpan(text: italicText, style: italicStyle));
      }
      cursor = match.end;
    }

    if (cursor < raw.length) {
      spans.add(TextSpan(text: raw.substring(cursor)));
    }

    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: spans,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    if (!_hasBlockMarkdown(text)) {
      return _buildInlineText(text, baseStyle);
    }

    final baseFontSize = baseStyle.fontSize ?? 14.0;
    final lines = text.split('\n');
    final children = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().isEmpty) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 6));
        }
        continue;
      }

      if (_rulePattern.hasMatch(line)) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Divider(
              height: 1,
              thickness: 1,
              color: (baseStyle.color ?? Colors.black).withValues(alpha: 0.16),
            ),
          ),
        );
        continue;
      }

      final headingMatch = _headingPattern.firstMatch(line);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final headingText = headingMatch.group(2)!.trim();
        final delta = switch (level) {
          1 => 4.0,
          2 => 2.5,
          3 => 1.5,
          _ => 0.5,
        };
        final headingStyle = baseStyle.copyWith(
          fontSize: baseFontSize + delta,
          fontWeight: level <= 2 ? FontWeight.w800 : FontWeight.w700,
          height: 1.3,
        );
        children.add(
          Padding(
            padding: EdgeInsets.only(
              top: children.isEmpty ? 0.0 : 6.0,
              bottom: 2.0,
            ),
            child: _buildInlineText(headingText, headingStyle),
          ),
        );
        continue;
      }

      final bulletMatch = _bulletPattern.firstMatch(line);
      if (bulletMatch != null) {
        final itemText = bulletMatch.group(1)!.trim();
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: baseStyle.copyWith(fontWeight: FontWeight.w700)),
                Expanded(child: _buildInlineText(itemText, baseStyle)),
              ],
            ),
          ),
        );
        continue;
      }

      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: _buildInlineText(line, baseStyle),
        ),
      );
    }

    if (children.isEmpty) {
      return Text(text, style: baseStyle);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
