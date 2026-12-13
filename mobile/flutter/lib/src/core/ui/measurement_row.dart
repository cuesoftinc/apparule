import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:material_ui/material_ui.dart';

/// AppMeasurementRow — the Figma `Measurement Row` set (16:79): a 60 px row
/// on a hairline with the label, one value in the chosen unit and a chevron
/// that opens the measure. [verify] adds the 8 px tight dot after the label.
class AppMeasurementRow extends StatelessWidget {
  const AppMeasurementRow({
    required this.label,
    required this.value,
    this.verify = false,
    this.verifyLabel,
    this.onPressed,
    super.key,
  }) : assert(!verify || verifyLabel != null, 'verifyLabel is required');

  final String label;

  /// For example `38.5 in` or `97.8 cm`.
  final String value;

  /// Figma `Verify=On`.
  final bool verify;
  final String? verifyLabel;

  /// Opens the measure; the row is display only when null.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final row = DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppLayoutTokens.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
          child: Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Expanded(
                child: Row(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: typography.body.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (verify)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: colors.stateTight,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                value,
                maxLines: 1,
                textAlign: TextAlign.end,
                style: typography.body.copyWith(color: colors.textSecondary),
              ),
              Icon(
                AppIcons.chevronRight,
                size: AppIconTokens.sm,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
    final press = onPressed;
    if (press == null) return row;
    return AppPressable(
      onPressed: press,
      semanticLabel: verify ? '$label, $value, $verifyLabel' : '$label, $value',
      excludeSemantics: true,
      builder: (context, state) => Stack(
        children: <Widget>[
          row,
          ...appControlOverlays(
            context,
            state,
            radius: BorderRadius.circular(radii.md),
          ),
        ],
      ),
    );
  }
}

/// AppMeasurementRowSkeleton — [AppMeasurementRow]'s loading layout: the same
/// 60 px row with its hairline, a [labelWidth] label line, the value line and
/// the chevron slot.
class AppMeasurementRowSkeleton extends StatelessWidget {
  const AppMeasurementRowSkeleton({this.labelWidth = 120, super.key});

  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppLayoutTokens.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
          child: Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SkeletonText(
                    style: typography.body,
                    width: labelWidth,
                  ),
                ),
              ),
              SkeletonText(style: typography.body, width: 56),
              const Skeleton.block(
                width: AppIconTokens.sm,
                height: AppIconTokens.sm,
                round: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
