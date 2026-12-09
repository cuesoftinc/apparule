import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// Light + dark [ThemeData] built from the Figma file A variables
/// (mobile-implementation.md §7). Components read tokens through the
/// [ThemeExtension]s — never raw hexes.
abstract final class AppTheme {
  static ThemeData light() => _build(AppColors.light, Brightness.light);

  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors colors, Brightness brightness) {
    const typography = AppTypography.standard;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accentDefault,
      onPrimary: colors.textOnAccent,
      secondary: colors.accentPressed,
      onSecondary: colors.textOnAccent,
      secondaryContainer: colors.accentTint,
      onSecondaryContainer: colors.accentPressed,
      error: colors.stateDanger,
      onError: colors.textOnAccent,
      surface: colors.bgGround,
      onSurface: colors.textPrimary,
      surfaceContainerLow: colors.bgSurface,
      surfaceContainer: colors.bgSurface,
      surfaceContainerHighest: colors.bgRaised,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.lineStrong,
      outlineVariant: colors.lineHairline,
    );
    final textTheme = _textTheme(colors, typography);

    return ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.bgGround,
      fontFamily: AppTypography.bodyFamily,
      textTheme: textTheme,
      dividerTheme: DividerThemeData(
        color: colors.lineHairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.bgGround,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: typography.heading.copyWith(color: colors.textPrimary),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.bgSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.accentTint,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? colors.accentPressed
                : colors.textSecondary,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => typography.label.copyWith(
            color: states.contains(WidgetState.selected)
                ? colors.accentPressed
                : colors.textSecondary,
          ),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[
        colors,
        AppSpacing.standard,
        AppRadii.standard,
        typography,
        AppMotion.standard,
      ],
    );
  }

  /// [light] or [dark] with [typography] in every text slot.
  static ThemeData themed(ThemeData base, AppTypography typography) {
    final colors = base.extension<AppColors>()!;
    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[
        for (final e in base.extensions.values)
          if (e is! AppTypography) e,
        typography,
      ],
      textTheme: _textTheme(colors, typography),
    );
  }

  static TextTheme _textTheme(AppColors colors, AppTypography typography) =>
      TextTheme(
        displaySmall: typography.display,
        headlineSmall: typography.title,
        titleLarge: typography.heading,
        titleMedium: typography.bodyStrong,
        bodyLarge: typography.body,
        bodyMedium: typography.body,
        bodySmall: typography.caption,
        labelLarge: typography.button,
        labelMedium: typography.bodyStrong,
        labelSmall: typography.label,
      ).apply(bodyColor: colors.textPrimary, displayColor: colors.textPrimary);
}
