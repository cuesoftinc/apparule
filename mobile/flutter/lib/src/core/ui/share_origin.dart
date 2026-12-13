import 'package:flutter/widgets.dart';

/// The rect the iPad share popover points at: the widget [context] draws,
/// read before any await. Null when it is not laid out.
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
