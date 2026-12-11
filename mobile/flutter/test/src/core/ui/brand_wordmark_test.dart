import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('BrandWordmark app kind', () {
    for (final brightness in Brightness.values) {
      testWidgets('is the 99 x 26 lockup with a regular 22 pt name '
          '(${brightness.name})', (tester) async {
        await pumpComponent(
          tester,
          const BrandWordmark(
            height: 26,
            kind: BrandWordmarkKind.app,
            semanticsLabel: 'Apparule',
          ),
          brightness: brightness,
        );

        expect(tester.getSize(find.byType(BrandWordmark)), const Size(99, 26));
        final wordmark = tester.getTopLeft(find.byType(BrandWordmark));
        final mark = find.byType(BrandMark);
        expect(tester.getSize(mark), const Size.square(17.6));
        final markOffset = tester.getTopLeft(mark) - wordmark;
        expect(markOffset.dx, moreOrLessEquals(0, epsilon: 0.01));
        expect(markOffset.dy, moreOrLessEquals(6.3, epsilon: 0.01));

        final letters = tester.widget<Text>(find.text('pparule'));
        expect(letters.style?.fontFamily, 'Space Grotesk');
        expect(letters.style?.fontWeight, FontWeight.w400);
        expect(letters.style?.fontSize, 22);
        expect(letters.style?.letterSpacing, -0.3);
        expect(
          tester.getTopLeft(find.text('pparule')).dx - wordmark.dx,
          moreOrLessEquals(18.7, epsilon: 0.01),
        );
        expect(letters.style?.color, colorsOf(brightness).textPrimary);
      });
    }

    testWidgets('scales with the requested height', (tester) async {
      await pumpComponent(
        tester,
        const BrandWordmark(
          height: 52,
          kind: BrandWordmarkKind.app,
          semanticsLabel: 'Apparule',
        ),
      );
      expect(tester.getSize(find.byType(BrandWordmark)), const Size(198, 52));
    });

    testWidgets('announces one name, not the mark and the letters', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const BrandWordmark(
          height: 26,
          kind: BrandWordmarkKind.app,
          semanticsLabel: 'Apparule',
        ),
      );
      expect(find.bySemanticsLabel('Apparule'), findsOneWidget);
      expect(find.bySemanticsLabel('pparule'), findsNothing);
      handle.dispose();
    });
  });

  group('BrandWordmark display kind', () {
    testWidgets('keeps the bold outlined artwork', (tester) async {
      await pumpComponent(
        tester,
        const BrandWordmark(height: 32, semanticsLabel: 'Apparule'),
      );
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.byType(BrandMark), findsNothing);
      expect(find.text('pparule'), findsNothing);
    });
  });
}
