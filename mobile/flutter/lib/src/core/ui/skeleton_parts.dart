import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// The height a line of [style] takes.
double skeletonLineHeight(TextStyle style) =>
    (style.fontSize ?? 14) * (style.height ?? 1.2);

/// One line of text: a bar of [width] in the line box [style] gives, so the
/// rows and blocks around it sit where the real text puts them.
class SkeletonTextBar extends StatelessWidget {
  const SkeletonTextBar({required this.style, this.width = 120, super.key});

  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) {
    final line = skeletonLineHeight(style);
    final bar = (style.fontSize ?? 14).clamp(0, line).toDouble();
    return SizedBox(
      height: line,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Skeleton.block(width: width, height: bar),
      ),
    );
  }
}

/// A paragraph of [lines] lines of [style], the last [lastFraction] of the
/// width.
class SkeletonParagraph extends StatelessWidget {
  const SkeletonParagraph({
    required this.style,
    this.lines = 3,
    this.lastFraction = 0.6,
    super.key,
  });

  final TextStyle style;
  final int lines;
  final double lastFraction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < lines; i++)
          SkeletonTextBar(
            style: style,
            width: i == lines - 1 ? box.maxWidth * lastFraction : box.maxWidth,
          ),
      ],
    ),
  );
}
