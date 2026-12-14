import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/boot_app.dart';
import '../../adaptive/adaptive_helpers.dart';

/// The tab bar starts to tighten within a few dp of scroll on each real tab
/// screen, not only in a harness: the screen's own scroller must reach the
/// shell's listener.
void main() {
  for (final location in <String>['/', '/discover', '/profile', '/reels']) {
    testWidgets('a few dp of scroll on $location starts the tab bar shrink', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      useWindow(tester, const Size(402, 874));
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        preferences: <String, Object>{'capture_guide_seen': true},
        overrides: <Override>[
          measureBodySurfaceProvider.overrideWithValue(
            (context, spec) => const SizedBox.expand(),
          ),
        ],
        settle: false,
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      routerOf(tester).go(location);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      final controller = BarScrollScope.maybeOf(
        tester.element(find.byType(AppTabBar)),
      )!;
      expect(controller.shrunk, 0);
      // A page shorter than the screen has nothing to scroll, and the bar
      // rightly stays (the seeded You has two looks).
      final scrollers = find
          .byType(Scrollable)
          .evaluate()
          .map((e) => (e as StatefulElement).state as ScrollableState)
          .where(
            (s) =>
                s.position.axis == Axis.vertical &&
                s.position.hasContentDimensions &&
                s.position.maxScrollExtent > 40,
          );
      if (scrollers.isEmpty) {
        markTestSkipped('$location has nothing to scroll over the fakes');
        debugDefaultTargetPlatformOverride = null;
        return;
      }

      final gesture = await tester.startGesture(const Offset(201, 520));
      var now = Duration.zero;
      // A brisk swipe, 1000 dp/s: past the 18 dp touch slop, then about
      // 14 dp of scroll.
      for (var i = 0; i < 4; i++) {
        now += const Duration(milliseconds: 8);
        await gesture.moveBy(const Offset(0, -8), timeStamp: now);
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(controller.shrunk, greaterThan(0), reason: location);
      await gesture.up();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
