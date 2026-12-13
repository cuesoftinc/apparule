import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonImage — a remote picture slot: a [SkeletonFill] sweep until the
/// first frame decodes, then the picture alone (the sweep stops with it).
/// A picture that fails draws nothing, so the slot's own fill shows, and
/// tells [onError] (once, after the frame) when one is given.
class SkeletonImage extends StatelessWidget {
  const SkeletonImage({
    required this.image,
    this.fit = BoxFit.cover,
    this.tone = SkeletonTone.defaultTone,
    this.gapless = false,
    this.onError,
    super.key,
  });

  final ImageProvider<Object> image;
  final BoxFit fit;
  final SkeletonTone tone;
  final bool gapless;
  final VoidCallback? onError;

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
      errorBuilder: (context, error, stack) => onError == null
          ? const SizedBox.shrink()
          : _ReportError(onError: onError!),
    );
  }
}

/// Draws nothing and reports the failure once, after the frame it was drawn
/// in (a build must not change state).
class _ReportError extends StatefulWidget {
  const _ReportError({required this.onError});

  final VoidCallback onError;

  @override
  State<_ReportError> createState() => _ReportErrorState();
}

class _ReportErrorState extends State<_ReportError> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onError();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
