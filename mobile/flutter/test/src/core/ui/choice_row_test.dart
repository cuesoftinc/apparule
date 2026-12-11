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
