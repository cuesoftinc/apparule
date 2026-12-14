import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_silhouette.dart';
import 'package:material_ui/material_ui.dart';

/// The three bodies an account can choose, each a choice row with its small
/// silhouette: Woman, Man and the Unisex body. [selected] is null before
/// anything is chosen (onboarding). [choices] narrows the rows (the Measure
/// portrait asks Woman or Man).
class BodyChoicePicker extends StatelessWidget {
  const BodyChoicePicker({
    required this.selected,
    required this.onChanged,
    this.choices = BodyChoice.values,
    super.key,
  });

  final BodyChoice? selected;
  final ValueChanged<BodyChoice>? onChanged;
  final List<BodyChoice> choices;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        for (final (choice, title, detail) in <(BodyChoice, String, String)>[
          (BodyChoice.women, l10n.bodyChoiceWomen, l10n.bodyChoiceWomenDetail),
          (BodyChoice.men, l10n.bodyChoiceMen, l10n.bodyChoiceMenDetail),
          (
            BodyChoice.neutral,
            l10n.bodyChoiceNeutral,
            l10n.bodyChoiceNeutralDetail,
          ),
        ])
          if (choices.contains(choice))
            AppChoiceRow(
              title: title,
              detail: detail,
              selected: selected == choice,
              leading: BodySilhouette(
                choice: choice,
                color: selected == choice
                    ? colors.accentDefault
                    : colors.textSecondary,
              ),
              onChanged: onChanged == null ? null : (_) => onChanged!(choice),
            ),
      ],
    );
  }
}

/// The loading drawing of [BodyChoicePicker]: the three choice rows, each
/// with its radio, silhouette box and two lines, ruled by the same hairline.
class BodyChoicePickerSkeleton extends StatelessWidget {
  const BodyChoicePickerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          for (var i = 0; i < 3; i++)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
                vertical: AppSpaceTokens.s14,
              ),
              decoration: BoxDecoration(
                border: rowHairline(colors),
              ),
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  const Skeleton.block(width: 24, height: 24, round: true),
                  Skeleton.block(
                    width: BodySilhouette.size.width,
                    height: BodySilhouette.size.height,
                    radius: 8,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s2,
                      children: <Widget>[
                        SkeletonText(
                          style: typography.bodyStrong,
                          width: 100,
                        ),
                        SkeletonText(style: typography.caption, width: 220),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
