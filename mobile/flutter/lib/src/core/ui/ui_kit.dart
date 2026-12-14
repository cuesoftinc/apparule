import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:material_ui/material_ui.dart';

/// The token extensions every part reads, in one place.
extension AppThemeContext on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
  AppTypography get appType => Theme.of(this).extension<AppTypography>()!;
  AppRadii get appRadii => Theme.of(this).extension<AppRadii>()!;
  AppMotion get appMotion => Theme.of(this).extension<AppMotion>()!;

  /// True when the system asks for no animation.
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}

/// A tappable rounded area: pointer cursor, hover, pressed, focus ring and
/// the disabled dim around [builder]'s drawing. The one wrapper every new
/// part uses, so no part hand-rolls a state layer.
class AppTapArea extends StatelessWidget {
  const AppTapArea({
    required this.onPressed,
    required this.builder,
    required this.radius,
    this.semanticLabel,
    this.selected,
    this.layerInset = 0,
    this.ringInset = 0,
    this.hoverColor,
    this.pressedColor,
    this.onLongPress,
    this.focusNode,
    this.isButton = true,
    this.excludeSemantics = true,
    this.dim = true,
    super.key,
  });

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, AppControlState state) builder;
  final BorderRadiusGeometry radius;
  final String? semanticLabel;
  final bool? selected;
  final double layerInset;
  final double ringInset;
  final Color? hoverColor;
  final Color? pressedColor;
  final FocusNode? focusNode;
  final bool isButton;
  final bool excludeSemantics;

  /// Dim to 40 percent when disabled.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onPressed: onPressed,
      onLongPress: onLongPress,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected,
      isButton: isButton,
      excludeSemantics: excludeSemantics && semanticLabel != null,
      builder: (context, state) {
        final body = Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            builder(context, state),
            ...appControlOverlays(
              context,
              state,
              radius: radius,
              layerInset: layerInset,
              ringInset: ringInset,
              hoverColor: hoverColor,
              pressedColor: pressedColor,
            ),
          ],
        );
        return dim ? appDim(state, body) : body;
      },
    );
  }
}

/// A circle or rounded fill with an optional image, shared by the thumbs
/// and covers that show a person's or a look's photo.
class AppPhoto extends StatelessWidget {
  const AppPhoto({
    required this.image,
    this.width,
    this.height,
    this.radius = 0,
    this.circle = false,
    this.fit = BoxFit.cover,
    this.child,
    super.key,
  });

  final ImageProvider<Object>? image;
  final double? width;
  final double? height;
  final double radius;
  final bool circle;
  final BoxFit fit;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgRaised,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          if (image != null)
            Positioned.fill(
              child: SkeletonImage(image: image!, fit: fit),
            ),
          ?child,
        ],
      ),
    );
  }
}

/// The one hairline under (or, with [top], over) a list row.
Border rowHairline(AppColors colors, {bool top = false}) => top
    ? Border(top: BorderSide(color: colors.lineHairline))
    : Border(bottom: BorderSide(color: colors.lineHairline));

/// A bottom sheet's hairline frame: top and sides, open at the bottom edge.
Border sheetHairline(AppColors colors) => Border(
  top: BorderSide(color: colors.lineHairline),
  left: BorderSide(color: colors.lineHairline),
  right: BorderSide(color: colors.lineHairline),
);
