import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppSwatch — the Figma `Fabric and Colour Swatch` set (18:198). A colour
/// swatch is a 32 px circle of [color]; a fabric swatch is a pill carrying
/// [label]. Selected is a 2 px accent border (colour) or the accent fill
/// (fabric). States follow the pointer, press, focus and a null [onPressed].
class AppSwatch extends StatelessWidget {
  /// A garment colour swatch.
  const AppSwatch.colour({
    required Color this.color,
    required this.semanticLabel,
    required this.onPressed,
    this.selected = false,
    this.focusNode,
    super.key,
  }) : label = null;

  /// A fabric swatch (for example "Ankara").
  const AppSwatch.fabric({
    required String this.label,
    required this.onPressed,
    this.selected = false,
    this.focusNode,
    super.key,
  }) : color = null,
       semanticLabel = label;

  /// The colour of a colour swatch; null for a fabric swatch.
  final Color? color;

  /// The fabric name; null for a colour swatch.
  final String? label;
  final String? semanticLabel;
  final bool selected;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  bool get _isColour => color != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.full);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected,
      excludeSemantics: true,
      builder: (context, state) {
        final Widget body;
        if (_isColour) {
          body = Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              borderRadius: radius,
              border: Border.all(
                color: selected ? colors.accentDefault : colors.lineStrong,
                width: selected ? 2 : 1,
              ),
            ),
          );
        } else {
          body = Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s14,
              vertical: AppSpaceTokens.s6,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.accentDefault : colors.bgSurface,
              borderRadius: radius,
              border: selected ? null : Border.all(color: colors.lineStrong),
            ),
            child: Text(
              label!,
              maxLines: 1,
              style: typography.label.copyWith(
                color: selected ? colors.textOnAccent : colors.textPrimary,
              ),
            ),
          );
        }
        // The layer and ring sit just outside the border on an unselected
        // swatch and outside the 2 px border on a selected colour swatch.
        final inset = _isColour && selected ? 2.0 : 1.0;
        final fabricSelected = !_isColour && selected;
        // The face keeps its size; the tap area is the 44 px slot around it.
        return appDim(
          state,
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppIconButton.touchTarget,
              minHeight: AppIconButton.touchTarget,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  body,
                  ...appControlOverlays(
                    context,
                    state,
                    radius: radius,
                    layerInset: fabricSelected ? 0 : inset,
                    ringInset: fabricSelected ? 0 : inset,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
