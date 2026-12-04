import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// AppStat — the Figma `Stat` (Plain): a secondary [label] over a [value] in
/// the Measure figure style, for example "Bust" and "36.5 in".
class AppStat extends StatelessWidget {
  const AppStat({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Column(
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
  }
}
