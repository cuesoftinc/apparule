import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

Offset? _lastTap;
DateTime? _lastTapAt;
bool _recording = false;

/// Starts noting where the last finger went down, so a share popover can
/// point at the control that was tapped. Call once after the binding starts.
void recordShareTaps() {
  if (_recording) return;
  _recording = true;
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is PointerDownEvent) {
      _lastTap = event.position;
      _lastTapAt = DateTime.now();
    }
  });
}

/// The widest and tallest widget whose own box is a fair target for the iPad
/// share popover; a bigger one (a whole page or panel) is not the control.
const double _controlMax = 320;

/// The rect the iPad share popover points at: the control that was tapped.
/// The widget [context] draws when it is control-sized, else the spot of the
/// tap that started the share (a page-sized context would anchor the popover
/// at the page's edge, away from the button). Read before any await. Null
/// when there is neither.
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  final rect = box is RenderBox && box.attached && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  if (rect != null && rect.width <= _controlMax && rect.height <= _controlMax) {
    return rect;
  }
  final at = _lastTap;
  final when = _lastTapAt;
  if (at != null &&
      when != null &&
      DateTime.now().difference(when) < const Duration(seconds: 3)) {
    return Rect.fromCenter(center: at, width: 2, height: 2);
  }
  return rect;
}
