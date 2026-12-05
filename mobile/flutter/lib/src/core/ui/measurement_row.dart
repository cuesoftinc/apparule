import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// AppMeasurementRow — the Figma `Measurement Row` set (16:79): label, inches
/// in the Measure figure style, centimetres and an edit pencil on a hairline
/// row. [verify] adds the tight-tint "Verify" badge after the label.
class AppMeasurementRow extends StatelessWidget {
  const AppMeasurementRow({
    required this.label,
    required this.inches,
    required this.centimetres,
    this.verify = false,
    this.verifyLabel,
    this.onEdit,
    this.editLabel,
    super.key,
  }) : assert(!verify || verifyLabel != null, 'verifyLabel is required'),
       assert(onEdit == null || editLabel != null, 'editLabel is required');

  final String label;

  /// For example `38.5 in`.
  final String inches;

  /// For example `97.8 cm`.
  final String centimetres;

  /// Figma `Verify=On`.
  final bool verify;
  final String? verifyLabel;

  /// The edit pencil; hidden when null.
  final VoidCallback? onEdit;
  final String? editLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    // Enlarged text stacks the figures under the label and scales them down
    // to the row, so no figure is squeezed out.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    // The badge drops under the label when the two do not fit side by side.
    final labelGroup = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpaceTokens.s8,
      runSpacing: AppSpaceTokens.s4,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: typography.body.copyWith(color: colors.textPrimary),
        ),
        if (verify) AppBadge(label: verifyLabel!, kind: AppBadgeKind.tight),
      ],
    );
    final figures = <Widget>[
      Text(
        inches,
        style: typography.measureFigure.copyWith(color: colors.textPrimary),
      ),
      const SizedBox(width: AppSpaceTokens.s12),
      SizedBox(
        width: stacked ? null : 56,
        child: Text(
          centimetres,
          textAlign: TextAlign.right,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
      ),
    ];
    final edit = onEdit == null
        ? null
        : AppIconButton(
            icon: AppIcons.edit,
            size: AppIconButtonSize.s,
            onPressed: onEdit,
            semanticLabel: editLabel!,
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s4,
                children: <Widget>[
                  labelGroup,
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: figures,
                            ),
                          ),
                        ),
                      ),
                      if (edit != null) ...<Widget>[
                        const SizedBox(width: AppSpaceTokens.s12),
                        edit,
                      ],
                    ],
                  ),
                ],
              )
            : Row(
                children: <Widget>[
                  Expanded(child: labelGroup),
                  const SizedBox(width: AppSpaceTokens.s12),
                  ...figures,
                  if (edit != null) ...<Widget>[
                    const SizedBox(width: AppSpaceTokens.s12),
                    edit,
                  ],
                ],
              ),
      ),
    );
  }
}
