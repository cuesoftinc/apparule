import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_silhouette.dart';
import 'package:material_ui/material_ui.dart';

/// The three bodies an account can choose, each a choice row with its small
/// silhouette: Woman, Man and the Unisex body. [selected] is null before
/// anything is chosen (onboarding).
class BodyChoicePicker extends StatelessWidget {
  const BodyChoicePicker({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final BodyChoice? selected;
  final ValueChanged<BodyChoice>? onChanged;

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
