import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppMeasurementRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('label, inches, centimetres and edit (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        var edits = 0;
        await pumpComponent(
          tester,
          SizedBox(
            width: 340,
            child: AppMeasurementRow(
              label: 'Bust',
              inches: '36.5 in',
              centimetres: '92.7 cm',
              onEdit: () => edits++,
              editLabel: 'Edit Bust',
            ),
          ),
          brightness: brightness,
        );
        expect(find.text('Bust'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('36.5 in')).style!.fontFamily,
          'Space Grotesk',
        );
        expect(
          tester.widget<Text>(find.text('92.7 cm')).style!.color,
          colors.textSecondary,
        );
        expect(find.byType(AppBadge), findsNothing);
        await tester.tap(find.byIcon(AppIcons.edit));
        expect(edits, 1);
      });
    }

    testWidgets('verify adds the Verify badge in the tight tint', (
      tester,
    ) async {
      // Tests render with the square Ahem font, so give the row room.
      await pumpComponent(
        tester,
        const SizedBox(
          width: 580,
          child: AppMeasurementRow(
            label: 'Sleeve',
            inches: '24.0 in',
            centimetres: '61.0 cm',
            verify: true,
            verifyLabel: 'Verify',
          ),
        ),
        size: const Size(600, 800),
      );
      final badge = tester.widget<AppBadge>(find.byType(AppBadge));
      expect(badge.kind, AppBadgeKind.tight);
      expect(badge.label, 'Verify');
    });

    testWidgets('no onEdit hides the pencil', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 340,
          child: AppMeasurementRow(
            label: 'Bust',
            inches: '36.5 in',
            centimetres: '92.7 cm',
          ),
        ),
      );
      expect(find.byIcon(AppIcons.edit), findsNothing);
    });
  });
}
