import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/weight_field.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// R38: the optional weight beside the height, canonical kg out.
void main() {
  late List<double?> reported;

  Future<void> pump(
    WidgetTester tester, {
    HeightUnit unit = HeightUnit.cm,
    double? kg,
  }) async {
    reported = <double?>[];
    tester.view
      ..physicalSize = const Size(393, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: WeightField(
              label: 'Weight (Optional)',
              unit: unit,
              valueKg: kg,
              onChanged: reported.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('starts empty and optional', (tester) async {
    await pump(tester);
    expect(find.text('Weight (Optional)'), findsOneWidget);
    expect(find.textContaining('Optional. Adds accuracy'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
  });

  testWidgets('typing kilograms reports canonical kg', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '68.5');
    expect(reported.last, 68.5);
  });

  testWidgets('typing pounds reports kg', (tester) async {
    await pump(tester, unit: HeightUnit.ftIn);
    expect(find.text('lb'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '150');
    expect(reported.last, 68.0);
  });

  testWidgets('out of the gate reports null and says the range', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    expect(reported.last, isNull);
    expect(find.text('Enter a weight from 25 to 300 kg.'), findsOneWidget);
  });

  testWidgets('clearing the box is valid and reports null', (tester) async {
    await pump(tester, kg: 70);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '70',
    );
    await tester.enterText(find.byType(TextField), '');
    expect(reported.last, isNull);
    expect(find.textContaining('Enter a weight from'), findsNothing);
  });
}
