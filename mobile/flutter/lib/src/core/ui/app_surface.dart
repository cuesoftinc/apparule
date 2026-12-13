import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppSurface — the Figma card surface the frames use for grouped content
/// (the Delete Account list, the Look Card): the surface fill, a hairline
/// border and the large radius. With [onPressed] it is a tappable row that
/// takes the pointer cursor, hover, pressed and focus states. [selected] is
/// the card open beside its list, on the accent tint; [edge] false draws the
/// white card of the iPad panes with no edge line.
class AppSurface extends StatelessWidget {
  const AppSurface({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpaceTokens.s16),
    this.onPressed,
    this.semanticLabel,
    this.focusNode,
    this.selected = false,
    this.edge = true,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Makes the surface tappable.
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool selected;
  final bool edge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radius = BorderRadius.circular(theme.extension<AppRadii>()!.lg);

    Widget surface() => DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? colors.accentTint : colors.bgSurface,
        borderRadius: radius,
        border: edge ? Border.all(color: colors.lineHairline) : null,
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onPressed == null) return surface();

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected ? true : null,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          surface(),
          ...appControlOverlays(
            context,
            state,
            radius: radius,
            layerInset: edge ? 1 : 0,
            ringInset: edge ? 1 : 0,
          ),
        ],
      ),
    );
  }
}
