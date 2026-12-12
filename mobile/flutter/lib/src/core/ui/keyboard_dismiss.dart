import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// KeyboardDismiss — a tap on the page outside a field, or a drag of a list,
/// closes the keyboard. A drag inside a field's own text scroll leaves it up.
class KeyboardDismiss extends StatelessWidget {
  const KeyboardDismiss({required this.child, super.key});

  final Widget child;

  void _dismiss() {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    if (focus == null || context == null) return;
    final editing =
        context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null;
    if (editing) focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: (event) {
        final hit = HitTestResult();
        WidgetsBinding.instance.hitTestInView(
          hit,
          event.position,
          event.viewId,
        );
        final onField = hit.path.any(
          (entry) => entry.target is RenderEditable,
        );
        if (!onField) _dismiss();
      },
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (note) {
          final inField =
              note.context?.findAncestorWidgetOfExactType<EditableText>() !=
              null;
          if (note.dragDetails != null && !inField) _dismiss();
          return false;
        },
        child: child,
      ),
    );
  }
}
