import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/paged_fakes.dart';
import '../../../../helpers/pump_app.dart';

/// The text with the debug underline a missing Material ancestor gives it.
List<String> _underlined(WidgetTester tester) => <String>[
  for (final rich in tester.widgetList<RichText>(find.byType(RichText)))
    if (rich.text.style?.decoration == TextDecoration.underline &&
        rich.text.style?.decorationStyle == TextDecorationStyle.double)
      rich.text.toPlainText(),
];

void main() {
  for (final size in const <Size>[Size(393, 852), Size(412, 915)]) {
    testWidgets('no text on the Reels page is drawn without a Material '
        'ancestor (${size.width.toInt()} wide)', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const ReelsScreen(),
        reelRepository: PagedReels(),
        materialAncestor: false,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(RichText), findsWidgets);
      expect(_underlined(tester), isEmpty);
      expect(
        find.ancestor(
          of: find.byType(PageView),
          matching: find.byType(Material),
        ),
        findsWidgets,
      );
    });
  }
}
