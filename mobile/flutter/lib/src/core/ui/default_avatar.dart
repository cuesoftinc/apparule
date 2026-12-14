import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// The picture shown for a person with no profile photo: a neutral head and
/// shoulders on a soft disc, the way Instagram does it. Drawn as our own
/// vector in palette tokens (disc: lineHairline, figure: textSecondary), so
/// Light and Dark follow the theme. Same geometry as web
/// `DefaultAvatarArt.tsx` (100 unit square).
class DefaultAvatarArt extends StatelessWidget {
  const DefaultAvatarArt({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return ExcludeSemantics(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: DefaultAvatarPainter(
            disc: colors.lineHairline,
            figure: colors.textSecondary.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

class DefaultAvatarPainter extends CustomPainter {
  const DefaultAvatarPainter({required this.disc, required this.figure});

  final Color disc;
  final Color figure;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 100;
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final origin = centre - Offset(50 * unit, 50 * unit);
    final paint = Paint()..color = figure;
    canvas
      ..drawCircle(centre, radius, Paint()..color = disc)
      ..save()
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
      )
      ..drawCircle(origin + Offset(50 * unit, 41 * unit), 20 * unit, paint)
      ..drawCircle(origin + Offset(50 * unit, 107 * unit), 41 * unit, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(DefaultAvatarPainter old) =>
      old.disc != disc || old.figure != figure;
}
