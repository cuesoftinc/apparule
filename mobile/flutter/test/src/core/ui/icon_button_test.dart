import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppIconButton',
    (onPressed) => AppIconButton(
      icon: AppIcons.heart,
      semanticLabel: 'Like',
      onPressed: onPressed,
    ),
    () => find.byIcon(AppIcons.heart),
  );

  group('AppIconButton variants', () {
    testWidgets(
      'faces are 20, 36, 40, 44 and 48 with their glyphs, taps at least 44',
      (
        tester,
      ) async {
        for (final size in AppIconButtonSize.values) {
          await pumpComponent(
            tester,
            AppIconButton(
              icon: AppIcons.heart,
              size: size,
              semanticLabel: 'Like',
              onPressed: () {},
            ),
          );
          expect(
            tester.getSize(find.byType(AppIconButton)),
            Size.square(
              size.box < AppIconButton.touchTarget
                  ? AppIconButton.touchTarget
                  : size.box,
            ),
          );
          expect(
            tester
                .getSize(
                  find.descendant(
                    of: find.byType(AppIconButton),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .width,
            size.box,
          );
          expect(
            tester.widget<Icon>(find.byIcon(AppIcons.heart)).size,
            size.glyph,
          );
        }
        expect(
          AppIconButtonSize.values.map((s) => (s.box, s.glyph)),
          <(double, double)>[(20, 12), (36, 20), (40, 20), (44, 24), (48, 24)],
        );
      },
    );

    testWidgets('carries its semantic label and selected state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        AppIconButton(
          icon: AppIcons.heart,
          semanticLabel: 'Like',
          selected: true,
          onPressed: () {},
        ),
      );
      expect(
        tester.getSemantics(find.byType(AppIconButton)),
        matchesSemantics(
          label: 'Like',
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
