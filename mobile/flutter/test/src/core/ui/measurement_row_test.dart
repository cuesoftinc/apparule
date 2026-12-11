import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppMeasurementRow', () {
    for (final brightness in Brightness.values) {
      testWidgets(
        'label, one value and a chevron that opens (${brightness.name})',
        (tester) async {
          final colors = colorsOf(brightness);
          var opened = 0;
          await pumpComponent(
            tester,
            SizedBox(
              width: 340,
              child: AppMeasurementRow(
                label: 'Bust',
                value: '36.5 in',
                onPressed: () => opened++,
              ),
            ),
            brightness: brightness,
          );
          expect(find.text('Bust'), findsOneWidget);
          expect(
            tester.widget<Text>(find.text('36.5 in')).style!.color,
            colors.textSecondary,
          );
          expect(tester.getSize(find.byType(AppMeasurementRow)).height, 60);
          expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
          await tester.tap(find.byIcon(AppIcons.chevronRight));
          expect(opened, 1);
        },
      );
    }

    testWidgets('verify adds the 8 px tight dot after the label', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 340,
          child: AppMeasurementRow(
            label: 'Bust span',
            value: '7.0 in',
            verify: true,
            verifyLabel: 'Verify',
          ),
        ),
      );
      final dot = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.constraints?.maxWidth == 8)
          .toList();
      expect(dot, hasLength(1));
    });

    testWidgets('no onPressed leaves the row display only', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 340,
          child: AppMeasurementRow(label: 'Bust', value: '36.5 in'),
        ),
      );
      expect(find.byType(AppMeasurementRow), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
    });
  });
}
