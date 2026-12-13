import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Choice Row` control axis (63:645).
enum AppChoiceControl { radio, checkbox }

/// AppChoiceRow — the Figma `Choice Row` set (63:645): a row ruled by a
/// bottom hairline with a 24 px radio or checkbox, a [title] and an optional
/// [detail]. Selection shows in the control alone. The whole row is the tap
/// target.
class AppChoiceRow extends StatelessWidget {
  const AppChoiceRow({
    required this.title,
    required this.selected,
    required this.onChanged,
    this.detail,
    this.trailing,
    this.leading,
    this.control = AppChoiceControl.radio,
    this.focusNode,
    super.key,
  });

  final String title;
  final String? detail;

  /// A widget after the text, for example a status pill.
  final Widget? trailing;

  /// A picture between the control and the text, for example a silhouette.
  final Widget? leading;
  final bool selected;
  final AppChoiceControl control;

  /// Called with the new value; `null` renders the Disabled state. A radio
  /// only ever reports `true`; a checkbox toggles.
  final ValueChanged<bool>? onChanged;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    const radius = BorderRadius.zero;
    final radio = control == AppChoiceControl.radio;

    return AppPressable(
      onPressed: onChanged == null
          ? null
          : () => onChanged!(radio || !selected),
      focusNode: focusNode,
      isButton: false,
      builder: (context, state) {
        final row = Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s14,
          ),
          decoration: BoxDecoration(
            border: rowHairline(colors),
          ),
          child: Row(
            children: <Widget>[
              _Control(selected: selected, radio: radio),
              const SizedBox(width: AppSpaceTokens.s12),
              if (leading != null) ...<Widget>[
                leading!,
                const SizedBox(width: AppSpaceTokens.s12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s2,
                  children: <Widget>[
                    Text(
                      title,
                      style: typography.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        style: typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: AppSpaceTokens.s8),
                trailing!,
              ],
            ],
          ),
        );
        return Semantics(
          container: true,
          enabled: onChanged != null,
          checked: selected,
          inMutuallyExclusiveGroup: radio,
          label: detail == null ? title : '$title. $detail',
          excludeSemantics: true,
          onTap: onChanged == null
              ? null
              : () => onChanged!(radio || !selected),
          child: appDim(
            state,
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                row,
                ...appControlOverlays(context, state, radius: radius),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Control extends StatelessWidget {
  const _Control({required this.selected, required this.radio});

  final bool selected;
  final bool radio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    if (radio) {
      return Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.bgSurface,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? colors.accentDefault : colors.lineStrong,
            width: selected ? 2 : 1.5,
          ),
        ),
        child: selected
            ? Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colors.accentDefault,
                  shape: BoxShape.circle,
                ),
              )
            : null,
      );
    }
    return SizedBox.square(
      dimension: 24,
      child: Center(
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: selected ? colors.accentDefault : colors.bgSurface,
            borderRadius: BorderRadius.circular(radii.xs),
            border: selected
                ? null
                : Border.all(color: colors.lineStrong, width: 1.5),
          ),
          child: selected
              ? Icon(
                  Icons.check,
                  size: AppIconTokens.compact,
                  color: colors.textOnAccent,
                )
              : null,
        ),
      ),
    );
  }
}
