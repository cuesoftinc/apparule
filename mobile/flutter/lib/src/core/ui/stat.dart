import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Stat` Style axis (26:341).
enum AppStatStyle { plain, tile }

/// AppStat — the Figma `Stat` (Plain and Tile): a secondary [label] over a
/// [value] in the Measure figure style, for example "Bust" and "36.5 in".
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

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
        Text(
          value,
          style: typography.measureFigure.copyWith(color: colors.textPrimary),
        ),
      ],
    );

    if (style == AppStatStyle.plain) return column;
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
