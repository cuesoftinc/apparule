import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppShutterButton',
    (onPressed) =>
        AppShutterButton(onPressed: onPressed, semanticLabel: 'Take photo'),
    () => find
        .descendant(
          of: find.byType(AppShutterButton),
          matching: find.byType(SizedBox),
        )
        .first,
  );

  group('AppShutterButton', () {
    for (final brightness in Brightness.values) {
      testWidgets('72 px ring with a 54 px accent core '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          AppShutterButton(onPressed: () {}, semanticLabel: 'Take photo'),
          brightness: brightness,
        );
        expect(
          tester.getSize(find.byType(AppShutterButton)),
          const Size(72, 72),
        );
        expect(fillOf(colors.accentDefault), findsOneWidget);
        final core = tester.getSize(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                (widget.decoration as BoxDecoration?)?.color ==
                    colors.accentDefault,
          ),
        );
        expect(core, const Size(54, 54));
      });
    }

    testWidgets('announces its label and reports taps', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await pumpComponent(
        tester,
        AppShutterButton(onPressed: () => taps++, semanticLabel: 'Take photo'),
      );
      expect(find.bySemanticsLabel('Take photo'), findsOneWidget);
      await tester.tap(find.byType(AppShutterButton));
      expect(taps, 1);
      handle.dispose();
    });
  });
}
