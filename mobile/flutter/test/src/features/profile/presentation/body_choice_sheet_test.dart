import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// The Measure portrait's body question: Woman or Man in the Settings body
/// rows, never the Unisex body, and Continue only once one is picked.
void main() {
  testWidgets('asks Woman or Man and answers the one picked', (tester) async {
    await tester.pumpApp(const Scaffold(body: SizedBox.expand()));
    final answer = showPortraitBodyChoiceSheet(
      tester.element(find.byType(SizedBox).first),
    );
    await tester.pumpAndSettle();

    expect(find.text('Which Body Should We Show?'), findsOneWidget);
    expect(find.text('Woman'), findsOneWidget);
    expect(find.text('Man'), findsOneWidget);
    expect(find.text('Unisex Body'), findsNothing);
    final cont = find.widgetWithText(Button, 'Continue');
    expect(tester.widget<Button>(cont).onPressed, isNull);

    await tester.tap(find.text('Man'));
    await tester.pumpAndSettle();
    expect(tester.widget<Button>(cont).onPressed, isNotNull);
    await tester.tap(cont);
    await tester.pumpAndSettle();

    expect(await answer, BodyChoice.men);
  });
}
