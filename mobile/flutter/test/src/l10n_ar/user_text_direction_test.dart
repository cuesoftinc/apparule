import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

/// Whether the last character of [finder]'s text sits to the right of the
/// first one.
bool _endsOnTheRight(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)).first,
  );
  final length = paragraph.text.toPlainText().length;
  final first = paragraph.getBoxesForSelection(
    const TextSelection(baseOffset: 0, extentOffset: 1),
  );
  final last = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: length - 1, extentOffset: length),
  );
  return last.first.left > first.first.left;
}

void main() {
  const english = 'Can you do it in ivory?';
  const arabic = 'هل يمكنك صنعه بالعاج؟';

  test('direction follows the first letter, not the app', () {
    expect(contentDirection(english), TextDirection.ltr);
    expect(contentDirection(arabic), TextDirection.rtl);
    expect(contentDirection('123'), isNull);
    expect(contentDirection('"$english"'), TextDirection.ltr);
  });

  testWidgets('an English message in the Arabic app ends with its mark on the '
      'right', (tester) async {
    await tester.pumpApp(
      const MessageBubble(
        side: MessageSide.received,
        kind: MessageKind.text,
        text: english,
      ),
      locale: const Locale('ar'),
    );

    expect(_endsOnTheRight(tester, find.byType(UserText)), isTrue);
  });

  testWidgets('an Arabic message in the English app still reads right to '
      'left', (tester) async {
    await tester.pumpApp(
      const MessageBubble(
        side: MessageSide.received,
        kind: MessageKind.text,
        text: arabic,
      ),
      locale: const Locale('en'),
    );

    expect(_endsOnTheRight(tester, find.byType(UserText)), isFalse);
  });
}
