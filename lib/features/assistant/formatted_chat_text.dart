import 'package:flutter/material.dart';

/// Renders AI and chat message text with inline `**bold**` Markdown formatting.
class FormattedChatText extends StatelessWidget {
  const FormattedChatText(
    this.text, {
    super.key,
    this.style,
  });

  final String text;
  final TextStyle? style;

  static final RegExp _boldPattern = RegExp(r'\*\*(.+?)\*\*', dotAll: true);

  @override
  Widget build(BuildContext context) {
    final matches = _boldPattern.allMatches(text).toList(growable: false);
    if (matches.isEmpty) {
      return Text(text, style: style);
    }

    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final boldStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final boldContent = match.group(1);
      if (boldContent != null && boldContent.isNotEmpty) {
        spans.add(TextSpan(text: boldContent, style: boldStyle));
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: spans,
      ),
    );
  }
}
