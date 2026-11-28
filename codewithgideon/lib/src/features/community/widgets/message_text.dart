import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Chat text with ```code blocks```, `inline code` and tappable links, the
/// same as the website's chat.
class MessageText extends StatelessWidget {
  const MessageText({
    super.key,
    required this.text,
    required this.style,
    required this.mine,
  });

  final String text;
  final TextStyle? style;

  /// Sent by the student: white text on teal.
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final codeBg = mine
        ? Colors.black.withValues(alpha: 0.25)
        : const Color(0xFF020617);
    final inlineBg = mine
        ? Colors.black.withValues(alpha: 0.25)
        : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9));
    final link = mine
        ? Colors.white
        : (isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E));

    final blocks = splitMessage(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final block in blocks)
          if (block.isCode)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: codeBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  block.text,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.4,
                    color: Color(0xFFF1F5F9),
                  ),
                ),
              ),
            )
          else
            Text.rich(
              TextSpan(
                style: style,
                children: [
                  for (final part in block.parts)
                    switch (part.kind) {
                      MessagePartKind.code => WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: inlineBg,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            part.text,
                            style: style?.copyWith(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                      MessagePartKind.link => WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: Semantics(
                          link: true,
                          child: GestureDetector(
                            onTap: () => launchUrl(
                              Uri.parse(part.text),
                              mode: LaunchMode.externalApplication,
                            ),
                            child: Text(
                              part.text,
                              style: style?.copyWith(
                                color: link,
                                decoration: TextDecoration.underline,
                                decorationColor: link,
                              ),
                            ),
                          ),
                        ),
                      ),
                      MessagePartKind.text => TextSpan(text: part.text),
                    },
                ],
              ),
            ),
      ],
    );
  }
}

enum MessagePartKind { text, code, link }

class MessagePart {
  const MessagePart(this.kind, this.text);

  final MessagePartKind kind;
  final String text;
}

class MessageBlock {
  const MessageBlock.code(this.text) : isCode = true, parts = const [];
  const MessageBlock.prose(this.parts) : isCode = false, text = '';

  final bool isCode;
  final String text;
  final List<MessagePart> parts;
}

final _inline = RegExp(r'(`[^`\n]+`|https?://[^\s)]+)');

/// Splits on ``` fences, then finds `code` and links in the prose between.
List<MessageBlock> splitMessage(String text) {
  final chunks = text.split('```');
  final blocks = <MessageBlock>[];
  for (var i = 0; i < chunks.length; i++) {
    final chunk = chunks[i];
    if (i.isOdd) {
      // Drop a language tag on the first line (```dart) and the last newline.
      final code = chunk
          .replaceFirst(RegExp(r'^[a-zA-Z0-9+#-]*\n'), '')
          .replaceFirst(RegExp(r'\n$'), '');
      blocks.add(MessageBlock.code(code));
      continue;
    }
    if (chunk.trim().isEmpty) continue;
    final parts = <MessagePart>[];
    var at = 0;
    for (final match in _inline.allMatches(chunk)) {
      if (match.start > at) {
        parts.add(
          MessagePart(MessagePartKind.text, chunk.substring(at, match.start)),
        );
      }
      final token = match.group(0)!;
      parts.add(
        token.startsWith('`')
            ? MessagePart(
                MessagePartKind.code,
                token.substring(1, token.length - 1),
              )
            : MessagePart(MessagePartKind.link, token),
      );
      at = match.end;
    }
    if (at < chunk.length) {
      parts.add(MessagePart(MessagePartKind.text, chunk.substring(at)));
    }
    blocks.add(MessageBlock.prose(parts));
  }
  return blocks;
}
