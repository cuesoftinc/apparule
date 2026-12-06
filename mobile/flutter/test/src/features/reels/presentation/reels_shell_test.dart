import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';

/// The Figma `Reels` frames: the Reel runs from the very top of the screen,
/// under the status bar, to the bar. iOS 393 x 852: under the floating pill
/// (top 775) down to the bottom edge. Android 412 x 915: down to the docked
/// bar's top (835), the bar closing the screen, so no empty band shows at
/// the bottom.
void main() {
  for (final android in <bool>[false, true]) {
    final name = android ? 'Android' : 'iOS';
    testWidgets('$name Reels run edge to edge, no empty band at the bottom', (
      tester,
    ) async {
      final size = android ? const Size(412, 915) : const Size(393, 852);
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: android ? 24 : 54, bottom: 16)
        ..viewPadding = FakeViewPadding(top: android ? 24 : 54, bottom: 16);
      debugDefaultTargetPlatformOverride = android
          ? TargetPlatform.android
          : TargetPlatform.iOS;
      addTearDown(tester.view.reset);
      try {
        await pumpBootedApp(
          tester,
          reducedMotion: true,
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
          preferences: <String, Object>{'capture_guide_seen': true},
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AppTabBar),
            matching: find.bySemanticsLabel('Reels'),
          ),
        );
        // The track repeats, so never settle: let the Reels read land.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(find.byType(ReelsScreen), findsOneWidget);

        final pager = tester.getRect(find.byType(PageView));
        final player = tester.getRect(find.byType(ReelPlayer).first);
        final bar = tester.getRect(find.byType(AppTabBar));

        expect(pager.top, 0);
        expect(player, pager);
        expect(pager.width, size.width);
        expect(bar.bottom, size.height);
        // iOS: the Reel runs under the pill to the screen's bottom edge.
        // Android: it ends where the docked bar starts, the bar closing it.
        expect(bar.top, android ? 835 : 775);
        expect(pager.bottom, android ? bar.top : size.height);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
