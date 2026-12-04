import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Icon Button` size axis (14:143): S 32, M 40, L 44.
enum AppIconButtonSize {
  s(32, 16),
  m(40, 20),
  l(44, 22);

  const AppIconButtonSize(this.box, this.glyph);

  /// Square edge in logical pixels.
  final double box;

  /// Glyph size in logical pixels.
  final double glyph;
}

/// AppIconButton — the Figma `Icon Button` set (14:143): a round control with
/// a surface fill and a strong hairline. [plain] drops the fill and border
/// (the Android header back button); [selected] is the accent-tint fill with
/// an accent border (Action Rail Liked and Saved).
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.size = AppIconButtonSize.m,
    this.plain = false,
    this.selected = false,
    this.iconColor,
    this.focusNode,
    super.key,
  });

  final IconData icon;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final String semanticLabel;
  final AppIconButtonSize size;
  final bool plain;
  final bool selected;

  /// Glyph colour override (on-media rails); text primary when null.
  final Color? iconColor;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final radii = Theme.of(context).extension<AppRadii>()!;
    final radius = BorderRadius.circular(radii.full);
    final glyphColor =
        iconColor ?? (selected ? colors.accentDefault : colors.textPrimary);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected ? true : null,
      excludeSemantics: true,
      builder: (context, state) {
        final fill = plain
            ? null
            : selected
            ? colors.accentTint
            : colors.bgSurface;
        final border = plain
            ? null
            : Border.all(
                color: selected ? colors.accentDefault : colors.lineStrong,
              );
        return appDim(
          state,
          SizedBox.square(
            dimension: size.box,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    border: border,
                    borderRadius: radius,
                  ),
                  child: Center(
                    child: Icon(icon, size: size.glyph, color: glyphColor),
                  ),
                ),
                ...appControlOverlays(
                  context,
                  state,
                  radius: radius,
                  layerInset: plain ? 0 : 1,
                  ringInset: plain ? 0 : 1,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
