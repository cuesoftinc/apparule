import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Stat` Style axis (26:341); [count] is the profile header's
/// number over its label, centred; [figure] is the Measure sheet's key
/// figures, a one-line label-face label over a one-line figure.
enum AppStatStyle { plain, tile, count, figure }

/// AppStat — the Figma `Stat` (Plain and Tile): a secondary [label] over a
/// [value] in the Measure figure style, for example "Bust" and "36.5 in".
/// [AppStatStyle.count] puts the number first (Posts, Followers).
class AppStat extends StatelessWidget {
  const AppStat({
    required this.label,
    required this.value,
    this.style = AppStatStyle.plain,
    super.key,
  });

  final String label;
  final String value;
  final AppStatStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    if (style == AppStatStyle.count) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            style: typography.countLarge.copyWith(
              fontSize: 16,
              height: 20 / 16,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.caption.copyWith(color: colors.textPrimary),
          ),
        ],
      );
    }
    final figure = style == AppStatStyle.figure;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: figure ? 1 : null,
          style: (figure ? typography.label : typography.caption).copyWith(
            color: colors.textSecondary,
          ),
        ),
        Text(
          value,
          maxLines: figure ? 1 : null,
          style: typography.measureFigure.copyWith(color: colors.textPrimary),
        ),
      ],
    );

    if (style == AppStatStyle.plain || figure) return column;
    return Container(
      padding: const EdgeInsets.all(AppSpaceTokens.s12),
      decoration: BoxDecoration(
        color: colors.bgRaised,
        borderRadius: BorderRadius.circular(theme.extension<AppRadii>()!.md),
      ),
      child: column,
    );
  }
}

/// AppStatSkeleton — [AppStat]'s loading layout: its label and figure lines
/// at the plain stat's own line heights.
class AppStatSkeleton extends StatelessWidget {
  const AppStatSkeleton({this.width = 56, super.key});

  final double width;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).extension<AppTypography>()!;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SkeletonText(style: type.caption, width: width * 0.8),
          SkeletonText(style: type.measureFigure, width: width),
        ],
      ),
    );
  }
}
