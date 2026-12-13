import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonText — the loading shape of [lines] lines of text set in [style]:
/// each line takes the style's own line box (font size times its line
/// height), so a loading block and the text that replaces it stack to the
/// same height. A line is [width] wide, or the full width when null; the last
/// of several lines is [lastFactor] of it. Nothing here is announced.
class SkeletonText extends StatelessWidget {
  const SkeletonText({
    required this.style,
    this.width,
    this.lines = 1,
    this.lastFactor = 0.6,
    super.key,
  });

  final TextStyle style;
  final double? width;
  final int lines;
  final double lastFactor;

  /// The height one line of [style] takes.
  static double lineHeight(TextStyle style) =>
      (style.fontSize ?? 14) * (style.height ?? 1.2);

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize ?? 14;
    final line = size * (style.height ?? 1.2);
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < lines; i++)
            SizedBox(
              height: line,
              width: width,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: i == lines - 1 && lines > 1 ? lastFactor : 1,
                  child: Skeleton.block(
                    width: double.infinity,
                    height: size * 0.75,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
