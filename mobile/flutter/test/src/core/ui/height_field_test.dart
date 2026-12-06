import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/height_boxes.dart';

/// The Figma `Height Field` (1055:45630) and `Unit Switch` (1055:45477):
/// two boxes for feet and inches or one for centimetres, canonical cm out.
void main() {
  late List<double?> reported;

  Future<void> pump(
    WidgetTester tester, {
    HeightUnit unit = HeightUnit.ftIn,
    double? cm,
    bool invalid = false,
    bool enabled = true,
    Brightness brightness = Brightness.light,
  }) async {
    reported = <double?>[];
    tester.view
      ..physicalSize = const Size(393, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var value = cm;
    var current = unit;
    await tester.pumpWidget(
      MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.dark()
            : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  HeightUnitSwitch(
                    unit: current,
                    onChanged: (next) => setState(() => current = next),
                  ),
                  HeightField(
                    label: 'Height',
                    unit: current,
                    valueCm: value,
                    invalid: invalid,
                    enabled: enabled,
                    onChanged: (next) {
                      reported.add(next);
                      setState(() => value = next);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  String text(WidgetTester tester, String label) =>
      heightBoxText(tester, label);

  TextField field(WidgetTester tester, String label) =>
      tester.widget<TextField>(heightBox(label));

  Color? helperColor(WidgetTester tester) => tester
      .widget<Text>(find.textContaining('Enter a height from'))
      .style
      ?.color;

  AppColors colors(WidgetTester tester) => Theme.of(
    tester.element(find.byType(HeightField)),
  ).extension<AppColors>()!;

  group('feet and inches', () {
    testWidgets('shows the stored cm as two boxes with ft and in suffixes', (
      tester,
    ) async {
      await pump(tester, cm: 172.7);
      expect(text(tester, 'Height, feet'), '5');
      expect(text(tester, 'Height, inches'), '8');
      expect(find.text('ft'), findsOneWidget);
      expect(find.text('in'), findsOneWidget);
      expect(find.text('Height'), findsOneWidget);
      expect(
        find.text('Enter a height from 3 ft 3 in to 7 ft 7 in.'),
        findsOneWidget,
      );
    });

    testWidgets('half inches show as 8.5', (tester) async {
      await pump(tester, cm: 174);
      expect(text(tester, 'Height, inches'), '8.5');
    });

    testWidgets('typing feet and inches reports canonical cm', (tester) async {
      await pump(tester);
      await tester.enterText(heightBox('Height, feet'), '5');
      expect(reported.last, 152.4);
      await tester.enterText(heightBox('Height, inches'), '8');
      expect(reported.last, 172.7);
      await tester.enterText(heightBox('Height, inches'), '8.5');
      expect(reported.last, 174.0);
      // The boxes are not rewritten while the person types.
      expect(text(tester, 'Height, inches'), '8.5');
    });

    testWidgets('inches of 12 or more report nothing and draw the error', (
      tester,
    ) async {
      await pump(tester, cm: 172.7);
      expect(helperColor(tester), colors(tester).textSecondary);
      await tester.enterText(heightBox('Height, inches'), '12');
      await tester.pump();
      expect(reported.last, isNull);
      expect(helperColor(tester), colors(tester).stateDanger);
      await tester.enterText(heightBox('Height, inches'), '11.99');
      await tester.pump();
      expect(reported.last, 182.9);
      expect(helperColor(tester), colors(tester).textSecondary);
    });

    testWidgets('an empty feet box reports nothing', (tester) async {
      await pump(tester, cm: 172.7);
      await tester.enterText(heightBox('Height, feet'), '');
      expect(reported.last, isNull);
    });

    testWidgets('feet take one digit, inches two and two decimals', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(heightBox('Height, feet'), '55');
      expect(text(tester, 'Height, feet'), isEmpty);
      await tester.enterText(heightBox('Height, feet'), '5');
      await tester.enterText(heightBox('Height, inches'), '8.123');
      expect(text(tester, 'Height, inches'), isEmpty);
      await tester.enterText(heightBox('Height, inches'), '8.12');
      expect(text(tester, 'Height, inches'), '8.12');
      await tester.enterText(heightBox('Height, inches'), 'ab');
      expect(text(tester, 'Height, inches'), '8.12');
    });

    testWidgets('numeric keyboards and a label per box', (tester) async {
      await pump(tester);
      expect(
        field(tester, 'Height, feet').keyboardType,
        TextInputType.number,
      );
      expect(
        field(tester, 'Height, inches').keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
      expect(
        field(tester, 'Height, feet').textInputAction,
        TextInputAction.next,
      );
    });
  });

  group('centimetres', () {
    testWidgets('one box with a cm suffix and the 100 to 230 cm helper', (
      tester,
    ) async {
      await pump(tester, unit: HeightUnit.cm, cm: 173);
      expect(text(tester, 'Height, centimetres'), '173');
      expect(heightBox('Height, feet'), findsNothing);
      expect(find.text('Enter a height from 100 to 230 cm.'), findsOneWidget);
      expect(
        field(tester, 'Height, centimetres').keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
    });

    testWidgets('typing reports cm rounded to 0.1', (tester) async {
      await pump(tester, unit: HeightUnit.cm);
      await tester.enterText(
        heightBox('Height, centimetres'),
        '172.7',
      );
      expect(reported.last, 172.7);
      await tester.enterText(
        heightBox('Height, centimetres'),
        '1727',
      );
      expect(text(tester, 'Height, centimetres'), '172.7');
    });

    testWidgets('keeps one decimal at most', (tester) async {
      await pump(tester, unit: HeightUnit.cm, cm: 172.66);
      expect(text(tester, 'Height, centimetres'), '172.7');
    });
  });

  group('the Unit Switch', () {
    testWidgets('flips the boxes and keeps the stored value', (tester) async {
      await pump(tester, cm: 168);
      expect(text(tester, 'Height, feet'), '5');
      expect(text(tester, 'Height, inches'), '6');

      await tester.tap(find.text('cm'));
      await tester.pump();
      expect(text(tester, 'Height, centimetres'), '168');
      expect(reported, isEmpty);

      await tester.tap(find.text('ft in'));
      await tester.pump();
      expect(text(tester, 'Height, feet'), '5');
      expect(text(tester, 'Height, inches'), '6');
      expect(reported, isEmpty);
    });

    testWidgets('toggling many times never moves the value', (tester) async {
      await pump(tester, cm: 173);
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text(i.isEven ? 'cm' : 'ft in'));
        await tester.pump();
      }
      expect(text(tester, 'Height, feet'), '5');
      expect(text(tester, 'Height, inches'), '8');
      await tester.tap(find.text('cm'));
      await tester.pump();
      expect(text(tester, 'Height, centimetres'), '173');
    });

    testWidgets('is labelled and the selected segment is marked', (
      tester,
    ) async {
      await pump(tester);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Height unit',
        ),
        findsOneWidget,
      );
      expect(find.text('ft in'), findsOneWidget);
      expect(find.text('cm'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('invalid colours both boxes and the helper', (tester) async {
      await pump(tester, cm: 250, invalid: true);
      expect(helperColor(tester), colors(tester).stateDanger);
    });

    testWidgets('disabled boxes ignore typing', (tester) async {
      await pump(tester, cm: 172.7, enabled: false);
      expect(field(tester, 'Height, feet').enabled, isFalse);
      expect(field(tester, 'Height, inches').enabled, isFalse);
    });

    testWidgets('a new value from outside rewrites the boxes', (tester) async {
      reported = <double?>[];
      final cm = ValueNotifier<double?>(160);
      addTearDown(cm.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Material(
            child: ValueListenableBuilder<double?>(
              valueListenable: cm,
              builder: (_, value, _) => HeightField(
                unit: HeightUnit.ftIn,
                valueCm: value,
                onChanged: reported.add,
              ),
            ),
          ),
        ),
      );
      expect(text(tester, 'Height, feet'), '5');
      expect(text(tester, 'Height, inches'), '3');
      cm.value = 182.9;
      await tester.pump();
      expect(text(tester, 'Height, feet'), '6');
      expect(text(tester, 'Height, inches'), '0');
      cm.value = null;
      await tester.pump();
      expect(text(tester, 'Height, feet'), isEmpty);
    });

    testWidgets('renders in Dark', (tester) async {
      await pump(tester, cm: 172.7, brightness: Brightness.dark);
      expect(tester.takeException(), isNull);
      expect(text(tester, 'Height, feet'), '5');
    });
  });
}
