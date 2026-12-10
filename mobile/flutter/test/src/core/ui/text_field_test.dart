import 'package:apparule/src/core/ui/text_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// The field's box: the 48 px container's decoration.
BoxDecoration _fieldDecoration(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(AppTextField),
          matching: find.byType(Container),
        )
        .first,
  );
  return box.decoration! as BoxDecoration;
}

void main() {
  group('AppTextField', () {
    for (final brightness in Brightness.values) {
      final colors = colorsOf(brightness);
      final tag = brightness.name;

      testWidgets(
        'Default is a 48 px boxed field with a strong hairline ($tag)',
        (
          tester,
        ) async {
          await pumpComponent(
            tester,
            const SizedBox(
              width: 320,
              child: AppTextField(label: 'Height', hintText: 'Enter height'),
            ),
            brightness: brightness,
          );
          final decoration = _fieldDecoration(tester);
          expect(decoration.color, colors.bgSurface);
          expect(decoration.borderRadius, isNotNull);
          final border = decoration.border! as Border;
          expect(border.bottom.color, colors.lineStrong);
          expect(border.bottom.width, 1);
          expect(border.top.color, colors.lineStrong);
          expect(
            tester.getSize(find.byType(TextField)).height,
            lessThanOrEqualTo(kFieldMinHeight),
          );
          expect(find.text('Height'), findsOneWidget);
          expect(find.text('Enter height'), findsOneWidget);
        },
      );

      testWidgets('Hover strengthens the edge ($tag)', (tester) async {
        await pumpComponent(
          tester,
          const SizedBox(width: 320, child: AppTextField(label: 'Height')),
          brightness: brightness,
        );
        await hoverOver(tester, find.byType(TextField));
        final border = _fieldDecoration(tester).border! as Border;
        expect(border.bottom.color, colors.textSecondary);
      });

      testWidgets('Focus is a 2 px focus ring ($tag)', (tester) async {
        await pumpComponent(
          tester,
          const SizedBox(width: 320, child: AppTextField(label: 'Height')),
          brightness: brightness,
        );
        await tester.tap(find.byType(TextField));
        await tester.pump();
        final border = _fieldDecoration(tester).border! as Border;
        expect(border.bottom.color, colors.focusRing);
        expect(border.bottom.width, 2);
      });

      testWidgets('Error is a 1.5 px danger rule with danger helper ($tag)', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          const SizedBox(
            width: 320,
            child: AppTextField(
              label: 'Height',
              helperText: 'Plain helper',
              errorText: 'Enter a number',
            ),
          ),
          brightness: brightness,
        );
        final border = _fieldDecoration(tester).border! as Border;
        expect(border.bottom.color, colors.stateDanger);
        expect(border.bottom.width, 1.5);
        expect(find.text('Plain helper'), findsNothing);
        expect(
          tester.widget<Text>(find.text('Enter a number')).style!.color,
          colors.stateDanger,
        );
      });

      testWidgets('Disabled is dimmed and rejects input ($tag)', (
        tester,
      ) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpComponent(
          tester,
          SizedBox(
            width: 320,
            child: AppTextField(
              label: 'Height',
              controller: controller,
              enabled: false,
            ),
          ),
          brightness: brightness,
        );
        final border = _fieldDecoration(tester).border! as Border;
        expect(border.bottom.color, colors.lineHairline);
        expect(dimmedTo(tester, find.byType(TextField), 0.4), isTrue);
        await tester.enterText(find.byType(TextField), '12');
        expect(controller.text, isEmpty);
      });
    }

    testWidgets('typing updates the controller and onChanged', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final changes = <String>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: AppTextField(
            label: 'Height',
            controller: controller,
            onChanged: changes.add,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '38.5');
      expect(controller.text, '38.5');
      expect(changes, <String>['38.5']);
    });

    testWidgets('unit suffix and helper line render', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 320,
          child: AppTextField(
            label: 'Bust',
            unit: 'in',
            helperText: 'Around the fullest part',
          ),
        ),
      );
      expect(find.text('in'), findsOneWidget);
      expect(find.text('Around the fullest part'), findsOneWidget);
    });

    testWidgets('obscureText hides the value', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 320,
          child: AppTextField(label: 'Secret', obscureText: true),
        ),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
    });
  });
}
