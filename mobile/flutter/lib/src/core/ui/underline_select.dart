import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// UnderlineSelect — the Figma `Select` (Input field with a chevron): a
/// label, a 52 px field ruled by a bottom hairline holding the chosen value
/// (or the hint) and a chevron, and an optional helper. Tapping calls
/// [onPressed], which opens the designed picker.
class UnderlineSelect extends StatelessWidget {
  const UnderlineSelect({
    required this.label,
    required this.onPressed,
    this.value,
    this.hintText,
    super.key,
  });

  final String label;
  final String? value;
  final String? hintText;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label, style: type.label.copyWith(color: colors.textPrimary)),
        const SizedBox(height: AppSpaceTokens.s6),
        AppTapArea(
          onPressed: onPressed,
          radius: BorderRadius.circular(context.appRadii.sm),
          semanticLabel: '$label, ${value ?? hintText ?? ''}',
          builder: (context, state) => Container(
            height: 52,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.lineHairline)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    value ?? hintText ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.body.copyWith(
                      color: value == null
                          ? colors.textSecondary
                          : colors.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  AppIcons.chevronDown,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
