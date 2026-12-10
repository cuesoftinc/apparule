import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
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
