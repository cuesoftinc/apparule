import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// FocusPhoto — a cover-fitted photo that keeps its subject in frame when
/// its box is wider than the picture: the iPad covers, bands and tiles of
/// fashion photos, where a centred crop shows a torso or a sleeve. The
/// photo fills its box from edge to edge at every width, with no fill,
/// fade or wash beside it. The Raised fill shows until the picture decodes,
/// as [AppPhoto]'s does.
class FocusPhoto extends StatelessWidget {
  const FocusPhoto({
    required this.image,
    this.alignment = FocusPhoto.head,
    super.key,
  });

  /// A person standing in a portrait photo: the head sits in the top tenth,
  /// so a wide crop keeps the top of the picture.
  static const Alignment head = Alignment(0, -0.9);

  final ImageProvider<Object>? image;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final picture = image;
    if (picture == null) {
      return ColoredBox(
        color: context.appColors.bgRaised,
        child: const SizedBox.expand(),
      );
    }
    return ColoredBox(
      color: context.appColors.bgRaised,
      child: Image(
        image: picture,
        fit: BoxFit.cover,
        alignment: alignment,
        width: double.infinity,
        height: double.infinity,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, synchronous) =>
            frame == null && !synchronous ? const SkeletonFill() : child,
        errorBuilder: (context, error, stack) => const SizedBox.shrink(),
      ),
    );
  }
}
