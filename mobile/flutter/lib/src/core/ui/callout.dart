import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:material_ui/material_ui.dart';

/// AppLeader — the Figma `Leader` lines (29:320, 29:584): a 1 px elbow
/// polyline from a point on the figure to its callout. [points] are in the
/// coordinate space of the box this widget fills (a stage canvas); [color]
/// is the accent on the 3D stage and the fit colour on the try-on stage.
class AppLeader extends StatelessWidget {
  const AppLeader({required this.points, this.color, super.key});

  final List<Offset> points;

  /// Line colour; the accent when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return IgnorePointer(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _LeaderPainter(points, color ?? colors.accentDefault),
        ),
      ),
    );
  }
}

class _LeaderPainter extends CustomPainter {
  const _LeaderPainter(this.points, this.color);

  final List<Offset> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_LeaderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.points != points;
}

/// AppFitRing — one flat ring of the try-on `Fit Rings` (29:568) around a
/// body region: a 1.5 px ellipse in the fit colour (green Fits, orange
/// Tight). [bounds] is in the coordinate space of the box this widget fills
/// (the figure). [tinted] adds the tight-tint disc behind the ring.
class AppFitRing extends StatelessWidget {
  const AppFitRing({
    required this.bounds,
    this.fit = AppFit.fits,
    this.tinted = false,
    super.key,
  });

  final Rect bounds;
  final AppFit fit;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final tight = fit == AppFit.tight;
    return IgnorePointer(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _RingPainter(
            bounds: bounds,
            color: tight ? colors.stateTight : colors.stateFits,
            tint: tinted ? colors.stateTightTint : null,
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.bounds, required this.color, this.tint});

  final Rect bounds;
  final Color color;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    if (tint != null) {
      canvas.drawPath(
        Path()..addOval(
          Rect.fromCenter(
            center: bounds.center,
            width: bounds.width + 1.5,
            height: bounds.height + 12,
          ),
        ),
        Paint()..color = tint!.withValues(alpha: 0.8),
      );
    }
    canvas.drawPath(
      Path()..addOval(bounds),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.bounds != bounds ||
      oldDelegate.color != color ||
      oldDelegate.tint != tint;
}

/// AppTurntable — the Figma `Turntable` (29:576): the 2 px strong-line
/// ellipse the try-on figure stands on.
class AppTurntable extends StatelessWidget {
  const AppTurntable({this.width = 170, this.height = 20, super.key});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: OvalBorder(
            side: BorderSide(
              color: colors.lineStrong,
              width: AppSpaceTokens.s2,
            ),
          ),
        ),
      ),
    );
  }
}
