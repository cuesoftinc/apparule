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

/// Counts popup routes (sheets, dialogs, menus) on a navigator, and the
/// see-through pages that dim what is under them (the comments sheet's
/// route): either one dims the rail and ground beside the content too.
class ModalDepthObserver extends NavigatorObserver {
  ModalDepthObserver(this.depth);

  final ValueNotifier<int> depth;

  /// A route that dims the page under it.
  static bool dims(Route<dynamic> route) =>
      route is PopupRoute ||
      (route is ModalRoute &&
          !route.opaque &&
          (route.barrierColor?.a ?? 0) > 0);

  /// The dimming routes now on the navigator. Counting the routes (not
  /// adding and taking one from a number a frame late) keeps two changes in
  /// one frame, a prompt and the sheet under it closing together, from
  /// leaving the depth above zero: the modal host would then stay on and its
  /// base page would swallow every tap.
  final Set<Route<dynamic>> _open = <Route<dynamic>>{};

  void _sync() {
    // Observers run during a navigator update: notify after the frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (depth.value != _open.length) depth.value = _open.length;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (dims(route) && _open.add(route)) _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final gone = oldRoute != null && _open.remove(oldRoute);
    final came = newRoute != null && dims(newRoute) && _open.add(newRoute);
    if (gone || came) _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_open.remove(route)) _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_open.remove(route)) _sync();
  }
}
