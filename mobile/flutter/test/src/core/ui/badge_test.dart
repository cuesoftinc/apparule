import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppBadge', () {
    for (final brightness in Brightness.values) {
      testWidgets('kinds read the ${brightness.name} variables', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        final expected = <AppBadgeKind, (Color, Color, IconData?)>{
          AppBadgeKind.fitsYou: (
            colors.stateFitsTint,
            colors.stateFits,
            AppIcons.check,
          ),
          AppBadgeKind.tight: (
            colors.stateTightTint,
            colors.stateTight,
            AppIcons.alertCircle,
          ),
          AppBadgeKind.neutral: (colors.bgGround, colors.textPrimary, null),
          AppBadgeKind.preview3d: (colors.bgRaised, colors.textSecondary, null),
        };
        for (final entry in expected.entries) {
          await pumpComponent(
            tester,
            AppBadge(label: 'Fits You', kind: entry.key),
            brightness: brightness,
          );
          expect(
            fillOf(entry.value.$1),
            findsOneWidget,
            reason: '${entry.key}',
          );
          expect(
            tester.widget<Text>(find.text('Fits You')).style!.color,
            entry.value.$2,
          );
          final glyph = entry.value.$3;
          if (glyph != null) {
            expect(find.byIcon(glyph), findsOneWidget);
          } else {
            expect(find.byType(Icon), findsNothing);
          }
        }
      });
    }

    testWidgets('is a 28 px pill with 12 px side padding', (tester) async {
      await pumpComponent(tester, const AppBadge(label: 'Neutral'));
      expect(tester.getSize(find.byType(AppBadge)).height, 28);
    });

    testWidgets('a long label ends in an ellipsis inside a narrow slot', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const SizedBox(width: 90, child: AppBadge(label: 'A very long badge')),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.text('A very long badge')).overflow,
        TextOverflow.ellipsis,
      );
    });
  });
}
