import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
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

  /// Campaign Draft: ground fill, primary text.
  draft,

  /// Campaign In Review: accent tint, clock.
  inReview,

  /// Campaign Rejected: orange tint, alert (Danger red is not used, D91).
  rejected,

  /// Campaign Scheduled: accent tint, calendar.
  scheduled,

  /// Campaign Active: green tint, play.
  active,

  /// Campaign Paused: raised fill, pause.
  paused,

  /// Campaign Budget Used: orange tint, alert.
  budgetUsed,

  /// Campaign Ended: raised fill, secondary text.
  ended,
}

/// AppBadge — the Figma `Badge` set (14:18): a 28 px status or tag pill.
/// Every instance of it on the app frames (Fit Preview Chip, 3D Preview Chip,
/// Accuracy Chip, Made to Measure) is this widget with another [label].
class AppBadge extends StatelessWidget {
  const AppBadge({
    required this.label,
    this.kind = AppBadgeKind.neutral,
    this.icon,
    super.key,
  });

  final String label;

  /// The tone, and the glyph when [icon] is not given. The glyphs of the
  /// campaign kinds (play, pause, calendar) mean campaign states: a badge
  /// for another kind of state borrows the tone and names its own [icon].
  final AppBadgeKind kind;

  /// The glyph in place of [kind]'s own.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final (Color fill, Color ink, IconData? kindGlyph) = switch (kind) {
      AppBadgeKind.fitsYou => (
        colors.stateFitsTint,
        colors.stateFits,
        AppIcons.check,
      ),
      AppBadgeKind.tight => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alertCircle,
      ),
      AppBadgeKind.neutral => (colors.bgGround, colors.textPrimary, null),
      AppBadgeKind.preview3d => (colors.bgRaised, colors.textSecondary, null),
      AppBadgeKind.draft => (colors.bgGround, colors.textPrimary, null),
      AppBadgeKind.inReview => (
        colors.accentTint,
        colors.accentPressed,
        AppIcons.clock,
      ),
      AppBadgeKind.rejected => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alert,
      ),
      AppBadgeKind.scheduled => (
        colors.accentTint,
        colors.accentPressed,
        AppIcons.calendar,
      ),
      AppBadgeKind.active => (
        colors.stateFitsTint,
        colors.stateFits,
        AppIcons.play,
      ),
      AppBadgeKind.paused => (
        colors.bgRaised,
        colors.textSecondary,
        AppIcons.pause,
      ),
      AppBadgeKind.budgetUsed => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alert,
      ),
      AppBadgeKind.ended => (colors.bgRaised, colors.textSecondary, null),
    };
    final glyph = icon ?? kindGlyph;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radii.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s12,
          vertical: AppSpaceTokens.s4,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (glyph != null) ...<Widget>[
              Icon(glyph, size: AppIconTokens.tiny, color: ink),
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
