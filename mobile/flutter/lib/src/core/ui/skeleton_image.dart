import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonImage — a remote picture slot: a [SkeletonFill] sweep until the
/// first frame decodes, then the picture alone (the sweep stops with it).
/// A picture that fails draws nothing, so the slot's own fill shows.
class SkeletonImage extends StatelessWidget {
  const SkeletonImage({
    required this.image,
    this.fit = BoxFit.cover,
    this.tone = SkeletonTone.defaultTone,
    this.gapless = false,
    super.key,
  });

  final ImageProvider<Object> image;
  final BoxFit fit;
  final SkeletonTone tone;
  final bool gapless;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: image,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      excludeFromSemantics: true,
      gaplessPlayback: gapless,
      frameBuilder: (context, child, frame, synchronous) =>
          frame == null && !synchronous ? SkeletonFill(tone: tone) : child,
      errorBuilder: (context, error, stack) => const SizedBox.shrink(),
    );
  }
}
