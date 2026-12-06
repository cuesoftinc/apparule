import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppFitReadout', () {
    for (final brightness in Brightness.values) {
      testWidgets('Fits and Tight (${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppFitReadout(title: 'Fits You', detail: 'Chest 36.5 in'),
          brightness: brightness,
        );
        expect(find.byIcon(AppIcons.check), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Fits You')).style!.color,
          colors.stateFits,
        );
        expect(fillOf(colors.bgSurface), findsOneWidget);
        expect(fillOf(colors.stateFitsTint), findsOneWidget);

        await pumpComponent(
          tester,
          const AppFitReadout(
            fit: AppFit.tight,
            title: 'Snug',
            detail: 'Chest 1 in under',
          ),
          brightness: brightness,
        );
        expect(find.byIcon(AppIcons.alertCircle), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Snug')).style!.color,
          colors.stateTight,
        );
        expect(fillOf(colors.stateTightTint), findsOneWidget);
      });
    }

    testWidgets('long copy ends in an ellipsis without overflow', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 180,
          child: AppFitReadout(
            title: 'Fits You very comfortably indeed',
            detail: 'A long detail line that cannot fit on one line',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('wrap fills the width and lets the detail wrap', (
      tester,
    ) async {
      const detail =
          'Most fields are within 0.6 in. Check the sleeve with a tape.';
      await pumpComponent(
        tester,
        const SizedBox(
          width: 353,
          child: AppFitReadout(
            title: 'High Confidence',
            detail: detail,
            wrap: true,
          ),
        ),
      );
      expect(tester.getSize(find.byType(AppFitReadout)).width, 353);
      final text = tester.widget<Text>(find.text(detail));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
