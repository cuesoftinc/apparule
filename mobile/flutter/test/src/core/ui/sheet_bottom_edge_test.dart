import 'package:apparule/src/core/ui/sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/notched.dart';
import '../../../helpers/pump_app.dart';

const Size _screen = Size(402, 874);

/// The app's shape: a tab-bar scaffold whose body is a nested navigator, the
/// way the StatefulShellRoute hosts each branch.
Widget _shell() => Scaffold(
  body: Navigator(
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      builder: (context) => Center(
        child: ElevatedButton(
          onPressed: () => Sheet.show<void>(
            context,
            title: 'Post Options',
            child: const SizedBox(height: 120, child: Text('Body')),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  ),
  bottomNavigationBar: const SizedBox(height: 64, child: Text('Tab bar')),
);

void main() {
  testWidgets(
    'sheet surface and scrim reach the screen bottom with a bottom inset',
    (tester) async {
      applyNotchedView(tester, size: _screen);
      await tester.pumpApp(_shell());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final surface = tester.getRect(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.byType(ClipRRect),
        ),
      );
      expect(surface.bottom, _screen.height, reason: 'sheet stops short');
      expect(surface.left, 0);
      expect(surface.right, _screen.width);

      final scrim = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is ModalBarrier && w.color == kModalDim,
        ),
      );
      expect(scrim, Offset.zero & _screen, reason: 'scrim stops short');

      final content = tester.getRect(find.text('Body'));
      expect(
        content.bottom,
        lessThanOrEqualTo(_screen.height - kNotchBottomInset),
        reason: 'content sits in the home indicator band',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'the same on the Android gesture bar',
    (tester) async {
      applyNotchedView(tester, size: _screen);
      await tester.pumpApp(_shell());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final surface = tester.getRect(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.byType(ClipRRect),
        ),
      );
      expect(surface.bottom, _screen.height);
      final scrim = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is ModalBarrier && w.color == kModalDim,
        ),
      );
      expect(scrim, Offset.zero & _screen);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
