import 'package:flutter/widgets.dart';

/// [child] at its own [ratio] (width over height): the largest box of that
/// shape that fits the room, centred, so a camera or a photo keeps its
/// shape in any window and never stretches to the room it is given.
class FitRatio extends StatelessWidget {
  const FitRatio({required this.ratio, required this.child, super.key});

  final double ratio;
  final Widget child;

  /// The size of the largest [ratio] box inside [room].
  static Size sizeIn(Size room, double ratio) {
    final width = room.width.isFinite ? room.width : double.infinity;
    final height = room.height.isFinite ? room.height : double.infinity;
    if (width.isInfinite && height.isInfinite) return Size.zero;
    if (height.isInfinite || (width / height) < ratio) {
      return Size(width, width / ratio);
    }
    return Size(height * ratio, height);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = sizeIn(box.biggest, ratio);
      return Center(
        child: SizedBox(width: size.width, height: size.height, child: child),
      );
    },
  );
}
