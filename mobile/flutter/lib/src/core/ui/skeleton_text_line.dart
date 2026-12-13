import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// SkeletonTextLine — the place one line of [style] takes: a slot as tall as
/// the loaded line, with a [Skeleton.block] bar centred in it, so a loading
/// row is as tall as the text that replaces it. [width] null fills the slot.
class SkeletonTextLine extends StatelessWidget {
  const SkeletonTextLine({required this.style, this.width, super.key});

  final TextStyle style;
  final double? width;

  /// The line height of [style] in logical pixels.
  static double lineHeight(TextStyle style) =>
      (style.fontSize ?? 14) * (style.height ?? 1.2);

  @override
  Widget build(BuildContext context) {
    final line = lineHeight(style);
    final bar = line - 2 * AppSpaceTokens.s4;
    return SizedBox(
      height: line,
      width: width,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Skeleton.block(
          width: width ?? double.infinity,
          height: bar < 8 ? 8 : bar,
        ),
      ),
    );
  }
}
