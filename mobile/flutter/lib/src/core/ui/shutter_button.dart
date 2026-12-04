import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppShutterButton — the Figma `Shutter` set (18:142): a 72 px ring with a
/// 54 px accent core. States Default / Hover / Pressed / Focus / Disabled
/// follow the pointer, press, keyboard focus and a null [onPressed].
class AppShutterButton extends StatelessWidget {
  const AppShutterButton({
    required this.onPressed,
    required this.semanticLabel,
    this.focusNode,
    super.key,
  });

  final VoidCallback? onPressed;
  final String semanticLabel;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final radii = Theme.of(context).extension<AppRadii>()!;
    final radius = BorderRadius.circular(radii.full);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      excludeSemantics: true,
      builder: (context, state) => appDim(
        state,
        SizedBox.square(
          dimension: 72,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.accentDefault, width: 3),
                  borderRadius: radius,
                ),
                child: Center(
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: colors.accentDefault,
                      borderRadius: radius,
                    ),
                  ),
                ),
              ),
              ...appControlOverlays(
                context,
                state,
                radius: radius,
                ringInset: 3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
