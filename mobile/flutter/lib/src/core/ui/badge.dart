import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Badge` kinds (14:18): tone and icon.
enum AppBadgeKind {
  /// Green tint, check icon.
  fitsYou,

  /// Orange tint, alert icon.
  tight,

  /// Ground fill, primary text.
  neutral,

  /// Raised fill, secondary text (the 3D Preview tag).
  preview3d,
}

/// AppBadge — the Figma `Badge` set (14:18): a 28 px status or tag pill.
/// Every instance of it on the app frames (Fit Preview Chip, 3D Preview Chip,
/// Accuracy Chip, Made to Measure) is this widget with another [label].
class AppBadge extends StatelessWidget {
  const AppBadge({
    required this.label,
    this.kind = AppBadgeKind.neutral,
    super.key,
  });

  final String label;
  final AppBadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final (Color fill, Color ink, IconData? glyph) = switch (kind) {
      AppBadgeKind.fitsYou => (
        colors.stateFitsTint,
        colors.stateFits,
        AppIcons.check,
      ),
      AppBadgeKind.tight => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alert,
      ),
      AppBadgeKind.neutral => (colors.bgGround, colors.textPrimary, null),
      AppBadgeKind.preview3d => (colors.bgRaised, colors.textSecondary, null),
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radii.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s12,
          vertical: AppSpaceTokens.s6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (glyph != null) ...<Widget>[
              Icon(glyph, size: 14, color: ink),
              const SizedBox(width: AppSpaceTokens.s6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.label.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
