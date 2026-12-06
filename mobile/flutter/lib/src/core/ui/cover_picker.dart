import 'package:apparule/src/core/l10n/l10n.dart';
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
    super.key,
  });

  final List<ImageProvider<Object>?> frames;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Opens the picker for an own cover; the upload tile shows when set.
  final VoidCallback? onUpload;

  static const double tileWidth = 62;
  static const double tileHeight = 88;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final l10n = context.l10n;
    final radius = BorderRadius.circular(context.appRadii.sm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              l10n.reelCoverLabel,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
            Text(
              l10n.reelCoverHint,
              style: type.caption.copyWith(color: colors.textSecondary),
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
                semanticLabel: l10n.reelCoverFrame(i + 1),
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
                semanticLabel: l10n.reelCoverUpload,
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
