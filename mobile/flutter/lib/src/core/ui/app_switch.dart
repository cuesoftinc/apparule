import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// Switch — the on/off atom for settings rows (design-silent in Figma, drawn
/// from the file's tokens): a 48 x 28 track with a 24 px knob. On fills the
/// accent, off draws the strong line; hover, pressed, focus and disabled come
/// from [AppPressable] like every other control.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.focusNode,
    super.key,
  });

  final bool value;

  /// `null` renders the disabled state (40% opacity, taps ignored).
  final ValueChanged<bool>? onChanged;

  /// Accessible name when the row's own label is not in the same node.
  final String? semanticLabel;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final motion = theme.extension<AppMotion>()!;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion ? Duration.zero : motion.fast;
    const radius = BorderRadius.all(Radius.circular(AppRadiusTokens.full));

    // One node: the name, the tap and the on/off state together, so a screen
    // reader announces a switch with its state.
    return MergeSemantics(
      child: AppPressable(
        onPressed: onChanged == null ? null : () => onChanged!(!value),
        focusNode: focusNode,
        semanticLabel: semanticLabel,
        isButton: false,
        builder: (context, state) => Semantics(
          toggled: value,
          // The face is 48 by 28; the tap area is 48 by 44.
          child: SizedBox(
            height: AppIconButton.touchTarget,
            child: Center(
              child: appDim(
                state,
                SizedBox(
                  width: 48,
                  height: 28,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      AnimatedContainer(
                        duration: duration,
                        curve: motion.standardEasing,
                        padding: const EdgeInsets.all(AppSpaceTokens.s2),
                        decoration: BoxDecoration(
                          color: value
                              ? colors.accentDefault
                              : colors.lineStrong,
                          borderRadius: radius,
                        ),
                        child: AnimatedAlign(
                          duration: duration,
                          curve: motion.standardEasing,
                          alignment: value
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: value
                                  ? colors.textOnAccent
                                  : colors.bgSurface,
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox(
                              width: AppSpaceTokens.s24,
                              height: AppSpaceTokens.s24,
                            ),
                          ),
                        ),
                      ),
                      ...appControlOverlays(context, state, radius: radius),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
