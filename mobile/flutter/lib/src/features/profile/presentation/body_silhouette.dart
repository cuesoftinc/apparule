import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:material_ui/material_ui.dart';

/// A small standing figure for a body choice: a Woman (shoulders narrower than
/// hips), a Man (shoulders wider than hips) or the Unisex body (even from
/// shoulder to hip), drawn flat in one [color].
class BodySilhouette extends StatelessWidget {
  const BodySilhouette({required this.choice, required this.color, super.key});

  static const Size size = Size(32, 64);

  final BodyChoice choice;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: size,
      painter: _SilhouettePainter(choice: choice, color: color),
    ),
  );
}

class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter({required this.choice, required this.color});

  final BodyChoice choice;
  final Color color;

  /// Half-widths, as a fraction of the box width, of the shoulders, waist and
  /// hips.
  (double, double, double) get _widths => switch (choice) {
    BodyChoice.women => (0.36, 0.24, 0.42),
    BodyChoice.men => (0.5, 0.4, 0.4),
    BodyChoice.neutral => (0.42, 0.34, 0.4),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final (shoulder, waist, hip) = _widths;
    canvas.drawCircle(Offset(cx, h * 0.1), h * 0.085, paint);
    final body = Path()
      ..moveTo(cx - w * shoulder, h * 0.22)
      ..quadraticBezierTo(cx, h * 0.18, cx + w * shoulder, h * 0.22)
      ..lineTo(cx + w * waist, h * 0.46)
      ..lineTo(cx + w * hip, h * 0.62)
      ..lineTo(cx + w * hip * 0.55, h * 0.98)
      ..lineTo(cx + w * 0.04, h * 0.98)
      ..lineTo(cx, h * 0.7)
      ..lineTo(cx - w * 0.04, h * 0.98)
      ..lineTo(cx - w * hip * 0.55, h * 0.98)
      ..lineTo(cx - w * hip, h * 0.62)
      ..lineTo(cx - w * waist, h * 0.46)
      ..close();
    canvas.drawPath(body, paint);
  }

  @override
  bool shouldRepaint(_SilhouettePainter old) =>
      old.choice != choice || old.color != color;
}
