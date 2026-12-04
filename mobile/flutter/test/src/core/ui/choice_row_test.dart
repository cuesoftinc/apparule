import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  for (final control in AppChoiceControl.values) {
    stateSuite(
      'AppChoiceRow ${control.name}',
      (onPressed) => SizedBox(
        width: 353,
        child: AppChoiceRow(
          title: 'Standard',
          detail: 'Ready in 5 days',
          selected: false,
          control: control,
          onChanged: onPressed == null ? null : (_) => onPressed(),
        ),
      ),
      () => find.text('Standard'),
    );
  }

  group('AppChoiceRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('selected is the accent tint with an accent border '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            child: AppChoiceRow(
              title: 'Standard',
              selected: false,
              onChanged: (_) {},
            ),
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.bgSurface), findsWidgets);
        expect(fillOf(colors.accentTint), findsNothing);
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            child: AppChoiceRow(
              title: 'Standard',
              selected: true,
              onChanged: (_) {},
            ),
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.accentTint), findsOneWidget);
        final row = tester
            .widgetList<Container>(find.byType(Container))
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((d) => d.color == colors.accentTint);
        expect((row.border! as Border).top.color, colors.accentDefault);
        expect((row.border! as Border).top.width, 1.5);
      });
    }

    testWidgets('a radio only ever reports true', (tester) async {
      final values = <bool>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 353,
          child: AppChoiceRow(
            title: 'Standard',
            selected: true,
            onChanged: values.add,
          ),
        ),
      );
      await tester.tap(find.text('Standard'));
      expect(values, <bool>[true]);
    });

    testWidgets('a checkbox toggles', (tester) async {
      final values = <bool>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 353,
          child: AppChoiceRow(
            title: 'Standard',
            selected: true,
            control: AppChoiceControl.checkbox,
            onChanged: values.add,
          ),
        ),
      );
      await tester.tap(find.text('Standard'));
      expect(values, <bool>[false]);
    });

    testWidgets('exposes checked and exclusive-group semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        SizedBox(
          width: 353,
          child: AppChoiceRow(
            title: 'Standard',
            detail: 'Ready in 5 days',
            selected: true,
            onChanged: (_) {},
          ),
        ),
      );
      expect(
        find.bySemanticsLabel('Standard. Ready in 5 days'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
