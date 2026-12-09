import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppSwitch',
    (onPressed) => AppSwitch(
      value: false,
      onChanged: onPressed == null ? null : (_) => onPressed(),
    ),
    () => find.descendant(
      of: find.byType(AppSwitch),
      matching: find.byType(AnimatedAlign),
    ),
  );

  group('AppSwitch', () {
    testWidgets('reports the flipped value on tap', (tester) async {
      bool? changed;
      await tester.pumpApp(
        AppSwitch(value: false, onChanged: (v) => changed = v),
      );

      await tester.tap(find.byType(AppSwitch));
      expect(changed, isTrue);
    });

    testWidgets('null onChanged renders the disabled state (taps '
        'ignored)', (tester) async {
      await tester.pumpApp(const AppSwitch(value: true, onChanged: null));

      await tester.tap(find.byType(AppSwitch));
      expect(
        tester.getSemantics(find.byType(AppSwitch)),
        isSemantics(
          hasEnabledState: true,
          isEnabled: false,
          hasToggledState: true,
          isToggled: true,
        ),
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('on fills the accent, off the strong line '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          AppSwitch(value: true, onChanged: (_) {}),
          brightness: brightness,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AnimatedContainer &&
                (w.decoration as BoxDecoration?)?.color == colors.accentDefault,
          ),
          findsOneWidget,
        );

        await pumpComponent(
          tester,
          AppSwitch(value: false, onChanged: (_) {}),
          brightness: brightness,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AnimatedContainer &&
                (w.decoration as BoxDecoration?)?.color == colors.lineStrong,
          ),
          findsOneWidget,
        );
      });
    }
  });
}
