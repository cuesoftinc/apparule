import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonTextLine — the loading drawing of one line of text: a slot as
/// tall as the loaded line of [style] with a bone centred in it, so a column
/// of skeleton lines is exactly as tall as the text it becomes. A null
/// [width] fills the slot's width.
class SkeletonTextLine extends StatelessWidget {
  const SkeletonTextLine({required this.style, this.width, super.key});

  final TextStyle style;
  final double? width;

  /// The slot height of one line of [style].
  static double slot(TextStyle style) =>
      (style.fontSize ?? 14) * (style.height ?? 1);

  @override
  Widget build(BuildContext context) {
    final bone = ((style.fontSize ?? 14) * 0.85).roundToDouble();
    return SizedBox(
      height: slot(style),
      width: width,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Skeleton.block(width: width ?? double.infinity, height: bone),
      ),
    );
  }
}
