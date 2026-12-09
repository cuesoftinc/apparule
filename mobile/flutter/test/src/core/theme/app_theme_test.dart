import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AppTheme', () {
    test('Light tokens resolve to the Figma file A values', () {
      final theme = AppTheme.light();

      final colors = theme.extension<AppColors>()!;
      expect(colors.bgGround, const Color(0xFFEEF1F6));
      expect(colors.bgSurface, const Color(0xFFFFFFFF));
      expect(colors.bgRaised, const Color(0xFFF5F7FA));
      expect(colors.lineHairline, const Color(0xFFDDE2EB));
      expect(colors.lineStrong, const Color(0xFFB9C2D2));
      expect(colors.textPrimary, const Color(0xFF1E2433));
      expect(colors.textSecondary, const Color(0xFF5A6478));
      expect(colors.textOnAccent, const Color(0xFFFFFFFF));
      expect(colors.accentDefault, const Color(0xFF6D5BE8));
      expect(colors.accentPressed, const Color(0xFF5B49D6));
      expect(colors.accentTint, const Color(0xFFECE9FD));
      expect(colors.stateFits, const Color(0xFF1F7A4D));
      expect(colors.stateTight, const Color(0xFFA34A14));
      expect(colors.stateDanger, const Color(0xFFB3382F));
      expect(colors.focusRing, const Color(0xFF6D5BE8));
      expect(colors.overlayHover, const Color(0x0F1E2433));
      expect(colors.overlayPressed, const Color(0x1F1E2433));

      final spacing = theme.extension<AppSpacing>()!;
      expect(spacing.s1, 4);
      expect(spacing.s2, 8);
      expect(spacing.s4, 16);

      final radii = theme.extension<AppRadii>()!;
      expect(radii.md, 12);
      expect(radii.lg, 16);
      expect(radii.full, 100);
      expect(radii.card, radii.lg);

      final typography = theme.extension<AppTypography>()!;
      expect(typography.display.fontFamily, 'Space Grotesk');
      expect(typography.display.fontSize, 36);
      expect(typography.title.fontWeight, FontWeight.w700);
      expect(typography.heading.fontWeight, FontWeight.w500);
      expect(typography.body.fontFamily, 'Plus Jakarta Sans');
      expect(typography.body.height, 21 / 14);
      expect(typography.button.fontSize, 15);
      expect(typography.measureFigure.fontSize, 20);
      expect(typography.label.letterSpacing, 0);

      final motion = theme.extension<AppMotion>()!;
      expect(motion.fast, const Duration(milliseconds: 120));
      expect(motion.base, const Duration(milliseconds: 200));
    });

    test('Dark carries the same names with its own values', () {
      final light = AppTheme.light().extension<AppColors>()!;
      final dark = AppTheme.dark().extension<AppColors>()!;

      expect(dark.bgGround, const Color(0xFF1B2130));
      expect(dark.bgSurface, const Color(0xFF242B3B));
      expect(dark.accentDefault, const Color(0xFFA296F4));
      expect(dark.textOnAccent, const Color(0xFF141824));
      expect(dark.overlayHover, const Color(0x14EEF1F6));
      expect(light.bgGround == dark.bgGround, isFalse);
      expect(light.textPrimary == dark.textPrimary, isFalse);

      // Mode-invariant tokens stay shared.
      expect(light.garmentIndigo, dark.garmentIndigo);
      expect(light.textOnMedia, dark.textOnMedia);
    });

    test('Compatibility names read the new tokens', () {
      final colors = AppTheme.light().extension<AppColors>()!;
      expect(colors.bg, colors.bgGround);
      expect(colors.bgElev, colors.bgSurface);
      expect(colors.border, colors.lineHairline);
      expect(colors.accentStart, colors.accentDefault);
      expect(colors.accentEnd, colors.accentDefault);
      expect(colors.error, colors.stateDanger);
    });

    test('Scaffold and scheme bind the ground and text tokens', () {
      final light = AppTheme.light();
      final colors = light.extension<AppColors>()!;
      expect(light.scaffoldBackgroundColor, colors.bgGround);
      expect(light.colorScheme.onSurface, colors.textPrimary);
      expect(light.colorScheme.outline, colors.lineStrong);
      expect(light.colorScheme.primary, colors.accentDefault);
    });
  });
}
