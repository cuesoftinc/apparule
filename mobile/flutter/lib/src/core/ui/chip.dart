import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppChip — the Figma `Chip` set (48:1115): a 36 px selectable pill.
/// iOS Selected is a solid accent fill; Android Selected is the accent tint
/// with a leading check.
class AppChip extends StatelessWidget {
  const AppChip({
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.unfilled = false,
    this.platform,
    this.focusNode,
    super.key,
  });

  /// The drawn pill's height; the tap area around it is
  /// [AppIconButton.touchTarget].
  static const double faceHeight =
      AppLayoutTokens.controlHeightSm - AppSpaceTokens.s4;

  final String label;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final bool selected;

  /// Off draws no fill, as Figma's Chip does on the ground (the capture Timer
  /// chip, 48:1052).
  final bool unfilled;
  final AppPlatform? platform;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final radius = BorderRadius.circular(radii.full);

    final fill = !selected
        ? (unfilled ? null : colors.bgSurface)
        : ios
        ? colors.accentDefault
        : colors.accentTint;
    final ink = !selected
        ? colors.textPrimary
        : ios
        ? colors.textOnAccent
        : colors.accentPressed;
    final showCheck = selected && !ios;

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      selected: selected,
      semanticLabel: label,
      excludeSemantics: true,
      builder: (context, state) => ConstrainedBox(
        // The face is 36; the tap area is 44.
        constraints: const BoxConstraints(
          minHeight: AppIconButton.touchTarget,
          minWidth: AppIconButton.touchTarget,
        ),
        child: Align(
          widthFactor: 1,
          heightFactor: 1,
          child: appDim(
            state,
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  height: faceHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s12,
                  ),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: radius,
                    border: selected
                        ? null
                        : Border.all(color: colors.lineHairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (showCheck) ...<Widget>[
                        Icon(
                          AppIcons.check,
                          size: AppIconTokens.small,
                          color: ink,
                        ),
                        const SizedBox(width: AppSpaceTokens.s6),
                      ],
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: typography.label.copyWith(color: ink),
                      ),
                    ],
                  ),
                ),
                ...appControlOverlays(
                  context,
                  state,
                  radius: radius,
                  layerInset: selected ? 0 : 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
