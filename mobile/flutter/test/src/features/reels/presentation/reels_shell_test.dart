import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';

const double _inset = 16;
final double _barFoot = math.max(
  AppLayoutTokens.barBottom,
  _inset - AppLayoutTokens.barSafeOverlap,
);

/// The Figma `Reels` frames: the Reel runs from the very top of the screen,
/// under the status bar, to the bottom edge, under the floating pill on both
/// platforms: iOS 393 x 852, Android 412 x 915. The pill is
/// [AppLayoutTokens.barHeight] tall, its foot [AppLayoutTokens.barBottom] up
/// from the edge on the 16 dp inset the test gives.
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
        ..padding = FakeViewPadding(top: android ? 24 : 54, bottom: _inset)
        ..viewPadding = FakeViewPadding(top: android ? 24 : 54, bottom: _inset);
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
        // The Reel runs under the pill to the screen's bottom edge.
        expect(bar.top, size.height - AppLayoutTokens.barHeight - _barFoot);
        expect(pager.bottom, size.height);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
