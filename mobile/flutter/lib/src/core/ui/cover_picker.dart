import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// CoverPicker — the Figma `Cover Picker`: a head with the title and a hint,
/// then 62 by 88 candidate frames with the chosen one marked by an accent
/// check, and a dashed upload tile at the end.
class CoverPicker extends StatelessWidget {
  const CoverPicker({
    required this.frames,
    required this.selected,
    required this.onSelect,
    this.onUpload,
    this.title = 'Cover',
    this.hint = 'Pick a frame or upload',
    this.uploadLabel = 'Upload a cover',
    this.frameLabel = _frame,
    super.key,
  });

  final List<ImageProvider<Object>?> frames;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Opens the picker for an own cover; the upload tile shows when set.
  final VoidCallback? onUpload;

  /// The words of the head, the frames and the upload tile.
  final String title;
  final String hint;
  final String uploadLabel;
  final String Function(int number) frameLabel;

  static String _frame(int number) => 'Cover $number';

  static const double tileWidth = 62;
  static const double tileHeight = 88;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.sm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(title, style: type.label.copyWith(color: colors.textPrimary)),
            const SizedBox(width: AppSpaceTokens.s12),
            // The hint gives way first: it wraps at large text sizes.
            Flexible(
              child: Text(
                hint,
                textAlign: TextAlign.end,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (var i = 0; i < frames.length; i++)
              AppTapArea(
                onPressed: () => onSelect(i),
                radius: radius,
                semanticLabel: frameLabel(i + 1),
                selected: i == selected,
                builder: (context, state) => SizedBox(
                  width: tileWidth,
                  height: tileHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Positioned.fill(
                        child: AppPhoto(
                          image: frames[i],
                          radius: context.appRadii.sm,
                        ),
                      ),
                      if (i == selected)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: colors.accentDefault,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              AppIcons.check,
                              size: 12,
                              color: colors.textOnAccent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (onUpload != null)
              AppTapArea(
                onPressed: onUpload,
                radius: radius,
                semanticLabel: uploadLabel,
                builder: (context, state) => CustomPaint(
                  painter: _DashedRRect(
                    color: colors.lineStrong,
                    radius: context.appRadii.sm,
                  ),
                  child: SizedBox(
                    width: tileWidth,
                    height: tileHeight,
                    child: Icon(
                      AppIcons.plus,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DashedRRect extends CustomPainter {
  const _DashedRRect({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        canvas.drawPath(metric.extractPath(at, at + 4), paint);
        at += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) =>
      old.color != color || old.radius != radius;
}
