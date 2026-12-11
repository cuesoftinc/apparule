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
