import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show photoGridDelegate;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// CoverPicker — the Figma `Cover Picker`: a head with the title and a hint,
/// then the candidate frames as the picture grid with the chosen one marked
/// by an accent check, and a dashed upload tile at the end.
class CoverPicker extends StatelessWidget {
  const CoverPicker({
    required this.frames,
    required this.selected,
    required this.onSelect,
    this.onUpload,
    this.title,
    this.hint,
    this.uploadLabel,
    this.frameLabel,
    super.key,
  });

  final List<ImageProvider<Object>?> frames;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Opens the picker for an own cover; the upload tile shows when set.
  final VoidCallback? onUpload;

  /// The words of the head, the frames and the upload tile.
  final String? title;
  final String? hint;
  final String? uploadLabel;
  final String Function(int number)? frameLabel;

  /// As many columns as 62 px frames fit 8 px apart, the count the picker
  /// has always shown at each width; the tiles take the picture grid shape.
  static int columnsFor(double width) =>
      ((width + 8) / 70).floor().clamp(1, 12);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              title ?? context.l10n.reelCoverLabel,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            // The hint gives way first: it wraps at large text sizes.
            Flexible(
              child: Text(
                hint ?? context.l10n.reelCoverHint,
                textAlign: TextAlign.end,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        LayoutBuilder(
          builder: (context, box) {
            final count = frames.length + (onUpload == null ? 0 : 1);
            return GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: photoGridDelegate(
                columns: columnsFor(box.maxWidth),
              ),
              itemCount: count,
              itemBuilder: (context, i) => i == frames.length
                  ? AppTapArea(
                      onPressed: onUpload,
                      radius: BorderRadius.zero,
                      semanticLabel:
                          uploadLabel ?? context.l10n.reelCoverUpload,
                      builder: (context, state) => CustomPaint(
                        painter: _DashedRect(color: colors.lineStrong),
                        child: SizedBox.expand(
                          child: Icon(
                            AppIcons.plus,
                            size: AppIconTokens.sm,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    )
                  : AppTapArea(
                      onPressed: () => onSelect(i),
                      radius: BorderRadius.zero,
                      semanticLabel:
                          frameLabel?.call(i + 1) ??
                          context.l10n.reelCoverFrame(i + 1),
                      selected: i == selected,
                      builder: (context, state) => Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          AppPhoto(image: frames[i]),
                          if (i == selected)
                            PositionedDirectional(
                              end: 4,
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
                                  size: AppIconTokens.micro,
                                  color: colors.textOnAccent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
            );
          },
        ),
      ],
    );
  }
}

class _DashedRect extends CustomPainter {
  const _DashedRect({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRect((Offset.zero & size).deflate(0.5));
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
  bool shouldRepaint(_DashedRect old) => old.color != color;
}
