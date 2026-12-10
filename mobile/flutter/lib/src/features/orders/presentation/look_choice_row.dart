import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/widgets.dart';

/// One of the look's own options (fabric or colour), picked from chips.
class LookChoiceRow extends StatelessWidget {
  const LookChoiceRow({
    required this.label,
    required this.options,
    required this.value,
    required this.onPick,
    super.key,
  });

  final String label;
  final List<String> options;
  final String value;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Text(
            label,
            style: context.appType.caption.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
          Wrap(
            spacing: AppSpaceTokens.s8,
            runSpacing: AppSpaceTokens.s8,
            children: <Widget>[
              for (final option in options)
                AppChip(
                  label: option,
                  selected: option == value,
                  onPressed: () => onPick(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
