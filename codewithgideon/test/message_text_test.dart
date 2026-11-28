import 'package:codewithgideon/src/features/community/widgets/message_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds code blocks, inline code and links', () {
    final blocks = splitMessage(
      'Try `Expanded` here:\n```dart\nRow(children: [])\n```\nDocs: https://flutter.dev/x',
    );
    expect(blocks.length, 3);
    expect(blocks[0].parts.map((p) => p.kind), [
      MessagePartKind.text,
      MessagePartKind.code,
      MessagePartKind.text,
    ]);
    expect(blocks[0].parts[1].text, 'Expanded');
    expect(blocks[1].isCode, isTrue);
    expect(blocks[1].text, 'Row(children: [])');
    expect(blocks[2].parts.last.kind, MessagePartKind.link);
    expect(blocks[2].parts.last.text, 'https://flutter.dev/x');
  });

  test('plain text stays one part', () {
    final blocks = splitMessage('Thanks, it works now.');
    expect(blocks.single.parts.single.kind, MessagePartKind.text);
  });
}
