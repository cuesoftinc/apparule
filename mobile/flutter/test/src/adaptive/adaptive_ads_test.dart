import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// Every ads screen at the iPad sizes: the rail names You as the place, the
/// New Campaign form has no rail, and no screen overflows its window.
void main() {
  test(
    'the Ads pages are pages of the You tab, New Campaign is full screen',
    () {
      for (final size in const <Size>[
        Size(744, 1133),
        Size(834, 1194),
        Size(1133, 744),
      ]) {
        final window = WindowClass.of(size);
        for (final path in <String>[
          '/ads',
          '/ads/cmp-1',
          '/ads/receipts',
          '/ads/cmp-1/review',
          '/ads/cmp-1/pay',
          '/ads/cmp-1/end',
          '/ads/cmp-1/add-budget',
        ]) {
          final spec = adaptiveSpecFor(path, window);
          expect(spec.rail, isTrue, reason: '$path at $size');
          expect(
            spec.active,
            AdaptiveDestination.you,
            reason: '$path at $size',
          );
        }
        for (final path in <String>['/ads/new', '/ads/cmp-1/edit']) {
          final spec = adaptiveSpecFor(path, window);
          expect(spec.rail, isFalse, reason: '$path at $size');
          // C84: the form draws its own media and pane on the whole window.
          expect(spec.kind, AdaptiveFrameKind.region, reason: '$path at $size');
          expect(spec.grey, isTrue, reason: '$path at $size');
        }
      }
    },
  );

  for (final size in adaptiveSizes.where((s) => s.size.width >= 600)) {
    for (final path in <String>[
      '/ads',
      '/ads/new',
      '/ads/cmp-adaora-mermaid',
      '/ads/cmp-adaora-mermaid/end',
      '/ads/cmp-adaora-mermaid/add-budget',
      '/ads/cmp-adaora-slip/review',
      '/ads/cmp-adaora-corset/review',
      '/ads/receipts',
    ]) {
      testWidgets('${size.name}: $path draws without overflow', (tester) async {
        useWindow(tester, size.size);
        await pumpBootedApp(
          tester,
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
          reducedMotion: true,
          preferences: <String, Object>{'capture_guide_seen': true},
          viewerPersona: ViewerPersona.designer,
          adsRepository: AdsRepositoryFake(),
        );
        routerOf(tester).go(path);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsWidgets);
      });
    }
  }

  for (final size in wholeScreenSizes) {
    testWidgets('${size.name}: New Campaign fills the window (C84)', (
      tester,
    ) async {
      useWindow(tester, size.size);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        reducedMotion: true,
        preferences: <String, Object>{'capture_guide_seen': true},
        viewerPersona: ViewerPersona.designer,
        adsRepository: AdsRepositoryFake(),
      );
      routerOf(tester).go('/ads/new');
      await tester.pumpAndSettle();
      expect(find.text('Choose What to Promote'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectWholeScreen(tester, reason: 'the creative step');
    });
  }
}
