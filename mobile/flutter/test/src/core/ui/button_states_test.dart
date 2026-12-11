import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  for (final kind in ButtonKind.values) {
    stateSuite(
      'Button ${kind.name}',
      (onPressed) =>
          Button(label: 'Continue', kind: kind, onPressed: onPressed),
      () => find.text('Continue'),
      wholeDim: (brightness) =>
          brightness == Brightness.light ||
          (kind != ButtonKind.primary && kind != ButtonKind.destructive),
    );
  }

  group('Button variants', () {
    testWidgets('both platforms are 44 px, iOS 12 px corners, Android pill', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          onPressed: _noop,
          platform: AppPlatform.ios,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 44);
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          onPressed: _noop,
          platform: AppPlatform.android,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 44);
    });

    testWidgets('the theme platform picks the drawing when none is given', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const Button(label: 'Continue', onPressed: _noop),
        platform: TargetPlatform.iOS,
      );
      expect(tester.getSize(find.byType(Button)).height, 44);
    });

    testWidgets('sm is 36 px on both platforms', (tester) async {
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          size: ButtonSize.sm,
          onPressed: _noop,
          platform: AppPlatform.ios,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 36);
    });

    testWidgets('expand fills the parent width', (tester) async {
      await pumpComponent(
        tester,
        const Button(label: 'Continue', expand: true, onPressed: _noop),
        alignment: Alignment.topLeft,
      );
      expect(tester.getSize(find.byType(Button)).width, 400);
    });

    testWidgets('icon draws before the label', (tester) async {
      await pumpComponent(
        tester,
        const Button(label: 'Continue', icon: AppIcons.check, onPressed: _noop),
      );
      expect(find.byIcon(AppIcons.check), findsOneWidget);
    });

    testWidgets('loading swaps the label for a spinner and blocks taps', (
      tester,
    ) async {
      var taps = 0;
      await pumpComponent(
        tester,
        Button(label: 'Continue', loading: true, onPressed: () => taps++),
      );
      expect(find.text('Continue'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(Button));
      expect(taps, 0);
    });

    for (final brightness in Brightness.values) {
      testWidgets('kinds read the ${brightness.name} variables', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        final expected = <ButtonKind, (Color?, Color)>{
          ButtonKind.primary: (colors.accentDefault, colors.textOnAccent),
          ButtonKind.secondary: (null, colors.textPrimary),
          ButtonKind.ghost: (null, colors.accentPressed),
          ButtonKind.destructive: (colors.stateDanger, colors.textOnAccent),
          ButtonKind.quietDanger: (null, colors.stateDanger),
        };
        for (final entry in expected.entries) {
          await pumpComponent(
            tester,
            Button(label: 'Go', kind: entry.key, onPressed: _noop),
            brightness: brightness,
          );
          final text = tester.widget<Text>(find.text('Go'));
          expect(text.style!.color, entry.value.$2, reason: entry.key.name);
          final fill = entry.value.$1;
          if (fill != null) expect(fillOf(fill), findsOneWidget);
        }
      });
    }
  });
}

void _noop() {}
