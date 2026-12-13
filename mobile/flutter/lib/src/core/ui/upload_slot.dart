import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// UploadSlot — the Figma `Upload Slot` (540:4321): a dashed tile that adds
/// media, or the picked image with a remove control. By default a 4:5 tile
/// [size] wide; [expand] fills the box it is given (a grid cell, a drop
/// area) and [showLabel] false leaves the plus alone.
class UploadSlot extends StatelessWidget {
  const UploadSlot({
    required this.label,
    required this.onPressed,
    this.image,
    this.onRemove,
    this.removeLabel,
    this.size = 104,
    this.expand = false,
    this.showLabel = true,
    this.radius,
    this.fill,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final ImageProvider<Object>? image;
  final VoidCallback? onRemove;
  final String? removeLabel;
  final double size;
  final bool expand;
  final bool showLabel;

  /// The corner radius; the medium radius when null.
  final double? radius;

  /// The drop area's fill; none when null.
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final corner = radius ?? context.appRadii.md;
    final radiusGeometry = BorderRadius.circular(corner);
    final tile = Stack(
      children: <Widget>[
        Positioned.fill(
          child: AppTapArea(
            onPressed: onPressed,
            radius: radiusGeometry,
            semanticLabel: label,
            builder: (context, state) => image != null
                ? AppPhoto(image: image, radius: corner)
                : DashedFrame(
                    radius: corner,
                    fill: fill,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            AppIcons.plus,
                            size: AppSpaceTokens.s24,
                            color: colors.textSecondary,
                          ),
                          if (showLabel) ...<Widget>[
                            const SizedBox(height: AppSpaceTokens.s4),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: context.appType.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ),
        if (image != null && onRemove != null)
          PositionedDirectional(
            top: 0,
            end: 0,
            child: AppIconButton(
              icon: AppIcons.close,
              onPressed: onRemove,
              semanticLabel: removeLabel ?? context.l10n.uiARemove,
              size: AppIconButtonSize.dot,
              style: AppIconButtonStyle.media,
              alignment: const AlignmentDirectional(2 / 3, -2 / 3),
            ),
          ),
      ],
    );
    return expand
        ? tile
        : SizedBox(width: size, height: size * 1.25, child: tile);
  }
}

/// DashedFrame — the 1.5 px dashed rounded rectangle of an add tile around
/// [child], optionally filled (Flutter's `Border` cannot dash, so the painter
/// walks the rrect path).
class DashedFrame extends StatelessWidget {
  const DashedFrame({
    required this.radius,
    required this.child,
    this.fill,
    super.key,
  });

  final double radius;
  final Widget child;
  final Color? fill;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashedBorder(color: context.appColors.lineStrong, radius: radius),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: SizedBox.expand(child: child),
    ),
  );
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder({required this.color, required this.radius});

  static const double _dash = 6;
  static const double _gap = 4;

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + _dash;
        canvas.drawPath(
          metric.extractPath(distance, math.min(next, metric.length)),
          paint,
        );
        distance = next + _gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
