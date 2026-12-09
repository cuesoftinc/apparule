import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive_helpers.dart';

const Key _content = Key('content');

Future<Rect> _contentRect(
  WidgetTester tester,
  Size size,
  String path, {
  AppPlatform platform = AppPlatform.ios,
}) async {
  useWindow(tester, size);
  final spec = adaptiveSpecFor(path, WindowClass.of(size));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AdaptiveFrame(
        spec: spec,
        platform: platform,
        rail: const SizedBox.shrink(),
        child: const SizedBox.expand(key: _content),
      ),
    ),
  );
  return tester.getRect(find.byKey(_content));
}

void main() {
  // C84: no route is the phone screen lifted into a centred column. Every
  // route of the app takes the region beside the rail, or the whole window
  // where it has no rail, at every iPad width and on both platforms.
  group('AdaptiveFrame never frames a phone column', () {
    const paths = <String>[
      '/',
      '/discover',
      '/explore',
      '/post/p',
      '/post/p/comments',
      '/under-review/r',
      '/reels',
      '/stories/own',
      '/create/post',
      '/create/story',
      '/create/reel',
      '/create/reel/details',
      '/create/reel/posting',
      '/messages',
      '/messages/new',
      '/messages/c1',
      '/messages/order/o1',
      '/notifications',
      '/orders',
      '/orders/o1',
      '/request/p1',
      '/profile',
      '/profile/edit',
      '/profile/someone/followers',
      '/settings',
      '/settings/account',
      '/settings/parent-approval',
      '/parent-approval',
      '/vault',
      '/capture',
      '/earnings',
      '/designer/onboarding',
      '/ads',
      '/ads/new',
      '/ads/a1',
      '/runways',
      '/events',
      '/events/e1',
      '/events/new',
      '/fashion-weeks',
      '/live/go',
      '/live/l1',
      '/signin',
      '/welcome',
      '/onboarding/age',
    ];
    for (final size in adaptiveSizes.where((s) => s.size.width >= 600)) {
      testWidgets('${size.name}: every route', (tester) async {
        for (final platform in AppPlatform.values) {
          for (final path in paths) {
            final rect = await _contentRect(
              tester,
              size.size,
              path,
              platform: platform,
            );
            final spec = adaptiveSpecFor(path, WindowClass.of(size.size));
            final clear = spec.rail
                ? AdaptiveMetrics.railClear(ios: platform.isIos)
                : 0.0;
            final where = '$path on ${platform.name}';
            expect(rect.left, clear, reason: where);
            expect(rect.right, size.size.width, reason: where);
          }
        }
      });
    }
  });

  group('AdaptiveFrame regions start after the rail', () {
    for (final size in adaptiveSizes.where((s) => s.size.width >= 600)) {
      testWidgets(size.name, (tester) async {
        final rect = await _contentRect(tester, size.size, '/reels');
        expect(rect.left, AdaptiveMetrics.railClearIos);
        expect(rect.right, size.size.width);
      });
      // C84: the feed and discovery pages lay themselves out across the
      // region, never in the phone column.
      testWidgets('${size.name}: the feed and discovery pages', (
        tester,
      ) async {
        for (final path in <String>[
          '/',
          '/discover',
          '/explore',
          '/post/p',
          '/post/p/comments',
          '/under-review/r',
        ]) {
          final rect = await _contentRect(tester, size.size, path);
          expect(rect.left, AdaptiveMetrics.railClearIos, reason: path);
          expect(rect.right, size.size.width, reason: path);
        }
      });
    }
  });
}
