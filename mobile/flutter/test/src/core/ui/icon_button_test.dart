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
      'faces are 40, 44 and 48 with 20, 22 and 24 glyphs, in a tap area of at least 44',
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
          <(double, double)>[(40, 20), (44, 22), (48, 24)],
        );
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets('default, plain and selected fills (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        Future<void> pump({bool plain = false, bool selected = false}) =>
            pumpComponent(
              tester,
              AppIconButton(
                icon: AppIcons.heart,
                semanticLabel: 'Like',
                plain: plain,
                selected: selected,
                onPressed: () {},
              ),
              brightness: brightness,
            );

        await pump();
        expect(fillOf(colors.bgSurface), findsOneWidget);
        await pump(plain: true);
        expect(fillOf(colors.bgSurface), findsNothing);
        await pump(selected: true);
        expect(fillOf(colors.accentTint), findsOneWidget);
        expect(
          tester.widget<Icon>(find.byIcon(AppIcons.heart)).color,
          colors.accentDefault,
        );
      });
    }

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
