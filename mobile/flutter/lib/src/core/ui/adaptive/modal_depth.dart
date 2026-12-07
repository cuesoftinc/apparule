import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// How many modal sheets and dialogs sit on the router's navigator; the
/// adaptive frame dims the ground and rail beside the column while one is up.
final Provider<ValueNotifier<int>> modalDepthProvider =
    Provider<ValueNotifier<int>>((ref) {
      final depth = ValueNotifier<int>(0);
      ref.onDispose(depth.dispose);
      return depth;
    });

/// Counts popup routes (sheets, dialogs, menus) on a navigator.
class ModalDepthObserver extends NavigatorObserver {
  ModalDepthObserver(this.depth);

  final ValueNotifier<int> depth;

  void _set(int value) {
    final next = value < 0 ? 0 : value;
    if (depth.value == next) return;
    // Observers run during a navigator update: notify after the frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => depth.value = next);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(depth.value + 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(depth.value - 1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _set(depth.value - 1);
  }
}
