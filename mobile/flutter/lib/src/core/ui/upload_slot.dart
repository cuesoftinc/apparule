import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// UploadSlot — the Figma `Upload Slot` (540:4321): a 4:5 dashed tile that
/// adds media, or the picked image with a remove control.
class UploadSlot extends StatelessWidget {
  const UploadSlot({
    required this.label,
    required this.onPressed,
    this.image,
    this.onRemove,
    this.removeLabel,
    this.size = 104,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final ImageProvider<Object>? image;
  final VoidCallback? onRemove;
  final String? removeLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.md);
    return SizedBox(
      width: size,
      height: size * 1.25,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: AppTapArea(
              onPressed: onPressed,
              radius: radius,
              semanticLabel: label,
              builder: (context, state) => image != null
                  ? AppPhoto(image: image, radius: context.appRadii.md)
                  : CustomPaint(
                      painter: _DashedBorder(
                        color: colors.lineStrong,
                        radius: context.appRadii.md,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              AppIcons.plus,
                              size: AppSpaceTokens.s24,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(height: AppSpaceTokens.s4),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: context.appType.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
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
              child: AppTapArea(
                onPressed: onRemove,
                radius: BorderRadius.circular(context.appRadii.full),
                semanticLabel: removeLabel ?? context.l10n.uiARemove,
                builder: (context, state) => SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: Container(
                      width: AppSpaceTokens.s24,
                      height: AppSpaceTokens.s24,
                      decoration: BoxDecoration(
                        color: colors.glassPill,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        AppIcons.close,
                        size: AppSpaceTokens.s14,
                        color: colors.textOnMedia,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder({required this.color, required this.radius});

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
        canvas.drawPath(metric.extractPath(distance, distance + 6), paint);
        distance += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
