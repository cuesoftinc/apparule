import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Overlay` Kind axis (625:24378).
enum MediaOverlayKind { dim, fadeTop, fadeBottom, fadeEdge }

/// MediaOverlay — the Figma `Overlay` set (625:24378): every scrim on media
/// (stories, reels, live, the feed bottom fade) built from the
/// `overlay/scrim` tokens. Fills its parent; ignores pointers.
class MediaOverlay extends StatelessWidget {
  const MediaOverlay({required this.kind, super.key});

  final MediaOverlayKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scrim = colors.overlayScrim;
    final mid = colors.overlayScrimMid;
    final clear = colors.overlayScrimClear;
    final Decoration decoration = switch (kind) {
      MediaOverlayKind.dim => BoxDecoration(color: mid),
      MediaOverlayKind.fadeTop => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[mid, clear],
        ),
      ),
      MediaOverlayKind.fadeBottom => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[clear, scrim],
        ),
      ),
      MediaOverlayKind.fadeEdge => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0, 0.25, 0.65, 1],
          colors: <Color>[mid, clear, clear, scrim],
        ),
      ),
    };
    return IgnorePointer(
      child: ExcludeSemantics(child: DecoratedBox(decoration: decoration)),
    );
  }
}
