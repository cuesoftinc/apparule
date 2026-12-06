import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppPageDots', () {
    for (final brightness in Brightness.values) {
      testWidgets('the current page is a 24 x 8 accent pill '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppPageDots(page: 2),
          brightness: brightness,
        );
        expect(fillOf(colors.accentDefault), findsOneWidget);
        expect(fillOf(colors.lineStrong), findsNWidgets(4));
        final pill = tester.getSize(
          find.ancestor(
            of: fillOf(colors.accentDefault),
            matching: find.byType(Container),
          ),
        );
        expect(pill, const Size(24, 8));
      });
    }

    testWidgets('count sets the number of dots', (tester) async {
      await pumpComponent(tester, const AppPageDots(page: 1, count: 3));
      expect(find.byType(Container), findsNWidgets(3));
    });

    testWidgets('announces page of count', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(tester, const AppPageDots(page: 3));
      expect(find.bySemanticsLabel('3 / 5'), findsOneWidget);
      handle.dispose();
    });
  });
}
