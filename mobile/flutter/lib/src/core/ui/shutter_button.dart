import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Shutter` Kind axis (18:155): Photo is the accent core, Video
/// the same ring with a record core that becomes a rounded square while
/// recording.
enum ShutterKind { photo, video }

/// AppShutterButton — the Figma `Shutter` set (18:155): a 72 px ring with a
/// 54 px accent core. States Default / Hover / Pressed / Focus / Disabled
/// follow the pointer, press, keyboard focus and a null [onPressed]. Video
/// draws [progress] (0 to 1, a Story to 15 s, a Reel to 20 s) as an arc
/// over the ring while [recording].
class AppShutterButton extends StatelessWidget {
  const AppShutterButton({
    required this.onPressed,
    required this.semanticLabel,
    this.kind = ShutterKind.photo,
    this.recording = false,
    this.progress = 0,
    this.focusNode,
    this.onMedia = false,
    super.key,
  });

  final VoidCallback? onPressed;
  final String semanticLabel;
  final ShutterKind kind;
  final bool recording;
  final double progress;
  final FocusNode? focusNode;

  /// The camera-chrome look over a live viewfinder: a white 4 px ring and a
  /// white 56 px disc (the Figma `Camera Chrome` Shutter), not the accent.
  final bool onMedia;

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
                  border: Border.all(
                    color: onMedia ? colors.textOnMedia : colors.accentDefault,
                    width: onMedia ? 4 : 3,
                  ),
                  borderRadius: radius,
                ),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: recording ? 28 : (onMedia ? 56 : 54),
                    height: recording ? 28 : (onMedia ? 56 : 54),
                    decoration: BoxDecoration(
                      color: kind == ShutterKind.video
                          ? colors.stateLiveBadge
                          : (onMedia
                                ? colors.textOnMedia
                                : colors.accentDefault),
                      borderRadius: recording
                          ? BorderRadius.circular(radii.sm)
                          : radius,
                    ),
                  ),
                ),
              ),
              if (kind == ShutterKind.video && recording)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _ProgressArc(
                      progress: progress.clamp(0, 1),
                      color: colors.stateLiveBadge,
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

class _ProgressArc extends CustomPainter {
  const _ProgressArc({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1.5);
    canvas.drawArc(
      rect,
      -3.14159265 / 2,
      3.14159265 * 2 * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5,
    );
  }

  @override
  bool shouldRepaint(_ProgressArc old) =>
      old.progress != progress || old.color != color;
}
