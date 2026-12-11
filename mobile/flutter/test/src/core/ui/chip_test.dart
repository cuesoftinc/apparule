import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppChip',
    (onPressed) => AppChip(label: 'Dresses', onPressed: onPressed),
    () => find.text('Dresses'),
  );

  group('AppChip variants', () {
    for (final brightness in Brightness.values) {
      testWidgets('iOS off and on (${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          AppChip(
            label: 'Dresses',
            onPressed: () {},
            platform: AppPlatform.ios,
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.bgSurface), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Dresses')).style!.color,
          colors.textPrimary,
        );
        await pumpComponent(
          tester,
          AppChip(
            label: 'Dresses',
            selected: true,
            onPressed: () {},
            platform: AppPlatform.ios,
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.accentDefault), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Dresses')).style!.color,
          colors.textOnAccent,
        );
        expect(find.byIcon(AppIcons.check), findsNothing);
      });

      testWidgets(
        'Android on is a tinted pill with a check (${brightness.name})',
        (tester) async {
          final colors = colorsOf(brightness);
          await pumpComponent(
            tester,
            AppChip(
              label: 'Dresses',
              selected: true,
              onPressed: () {},
              platform: AppPlatform.android,
            ),
            brightness: brightness,
          );
          expect(fillOf(colors.accentTint), findsOneWidget);
          expect(find.byIcon(AppIcons.check), findsOneWidget);
          expect(
            tester.widget<Text>(find.text('Dresses')).style!.color,
            colors.accentPressed,
          );
        },
      );
    }

    testWidgets('is 36 px tall', (tester) async {
      await pumpComponent(tester, AppChip(label: 'Dresses', onPressed: () {}));
      expect(tester.getSize(find.byType(AppChip)).height, 36);
    });

    testWidgets('announces selected', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        AppChip(label: 'Dresses', selected: true, onPressed: () {}),
      );
      expect(
        tester.getSemantics(find.byType(AppChip)),
        matchesSemantics(
          label: 'Dresses',
          isButton: true,
          isEnabled: true,
          isSelected: true,
          hasEnabledState: true,
          hasSelectedState: true,
          hasTapAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });
  });
}
