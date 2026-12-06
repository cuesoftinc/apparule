import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/check_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppCheckRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('Passed is a green tick (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 340,
            child: AppCheckRow(
              title: 'Good lighting',
              trailing: 'Both photos',
              detail: 'hidden when passed',
            ),
          ),
          brightness: brightness,
        );
        expect(find.byIcon(AppIcons.check), findsOneWidget);
        expect(
          tester.widget<Icon>(find.byIcon(AppIcons.check)).color,
          colors.stateFits,
        );
        expect(fillOf(colors.stateFitsTint), findsOneWidget);
        expect(find.text('hidden when passed'), findsNothing);
        expect(find.text('Both photos'), findsOneWidget);
      });

      testWidgets('Fix is an orange alert with guidance (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 340,
            child: AppCheckRow(
              status: AppCheckStatus.fix,
              title: 'Arms away from body',
              trailing: 'Side photo',
              detail: 'Hold your arms slightly out.',
            ),
          ),
          brightness: brightness,
        );
        expect(find.byIcon(AppIcons.alertCircle), findsOneWidget);
        expect(
          tester.widget<Icon>(find.byIcon(AppIcons.alertCircle)).color,
          colors.stateTight,
        );
        expect(fillOf(colors.stateTightTint), findsOneWidget);
        expect(find.text('Hold your arms slightly out.'), findsOneWidget);
      });
    }
  });
}
