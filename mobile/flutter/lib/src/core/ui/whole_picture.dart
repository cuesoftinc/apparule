import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// A picture shown whole in a box of any shape (C84): the photo at its own
/// shape, never cropped, centred over a soft, blurred fill of itself, so a
/// tall garment keeps its head and its hem in a wide box and the box still
/// reads as one picture from edge to edge.
class WholePicture extends StatelessWidget {
  const WholePicture({
    required this.image,
    this.child,
    this.aspect,
    super.key,
  }) : assert(child == null || aspect != null, 'a child needs its aspect');

  /// The photo: the fill behind, and the middle when there is no [child].
  final ImageProvider image;

  /// What stands in the middle at [aspect] (a post's media with its own
  /// controls); the photo itself at its own shape when null.
  final Widget? child;

  /// Width over height of [child].
  final double? aspect;

  /// The child's box in [box] at [aspect], as large as fits.
  static Size fit(Size box, double aspect) {
    var width = box.width;
    var height = width / aspect;
    if (height > box.height) {
      height = box.height;
      width = height * aspect;
    }
    return Size(width.floorToDouble(), height.floorToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) {
          final middle = child == null
              ? Image(
                  image: image,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                )
              : SizedBox.fromSize(
                  size: fit(box.biggest, aspect!),
                  child: child,
                );
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(color: colors.bgRaised),
              ExcludeSemantics(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                  child: Image(image: image, fit: BoxFit.cover),
                ),
              ),
              // The fill leans to the page's own ground, so it stays soft.
              IgnorePointer(
                child: ColoredBox(
                  color: colors.bgSurface.withValues(alpha: 0.4),
                ),
              ),
              Center(child: middle),
            ],
          );
        },
      ),
    );
  }
}
