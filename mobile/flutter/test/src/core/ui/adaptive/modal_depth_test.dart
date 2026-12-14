import 'dart:async';

import 'package:apparule/src/core/ui/adaptive/modal_depth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A prompt and the sheet under it closing in one frame (Discard on the
/// comments sheet) must leave the modal depth at zero: a depth stuck above
/// zero keeps the modal host on, and its base page swallows every tap.
void main() {
  testWidgets('depth is zero after two modals close together', (tester) async {
    final depth = ValueNotifier<int>(0);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: <NavigatorObserver>[ModalDepthObserver(depth)],
        home: const SizedBox.shrink(),
      ),
    );

    final state = navigator.currentState!;
    final routes = <Route<void>>[
      for (var i = 0; i < 2; i++)
        RawDialogRoute<void>(
          pageBuilder: (context, a, b) => const SizedBox.shrink(),
          barrierColor: const Color(0x5C000000),
        ),
    ];
    unawaited(state.push(routes[0]));
    await tester.pumpAndSettle();
    unawaited(state.push(routes[1]));
    await tester.pumpAndSettle();
    expect(depth.value, 2);

    state
      ..pop()
      ..pop();
    await tester.pumpAndSettle();
    expect(depth.value, 0);
  });
}
