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
  const rightOfRail = AdaptiveMetrics.railClearIos + AdaptiveMetrics.railGap;

  // A column frame: New Message keeps one at every iPad width.
  const column = '/messages/new';

  group('AdaptiveFrame columns are centred on the window', () {
    for (final size in adaptiveSizes.where((s) => s.size.width >= 600)) {
      testWidgets('${size.name}: a column route', (tester) async {
        final rect = await _contentRect(tester, size.size, column);
        expect(rect.center.dx, closeTo(size.size.width / 2, 0.5));
        expect(rect.left, greaterThanOrEqualTo(rightOfRail));
      });
    }

    testWidgets('the frame widths are the Figma ones', (tester) async {
      final widths = <double>{
        for (final size in <Size>[
          const Size(744, 1133),
          const Size(834, 1194),
          const Size(1133, 744),
        ])
          (await _contentRect(tester, size, column)).width,
      };
      expect(widths, <double>{468, 528, 561});
    });

    testWidgets('a column never goes under the rail from 600 up', (
      tester,
    ) async {
      for (final width in <double>[600, 640, 700, 780, 839, 840, 900, 1024]) {
        for (final platform in AppPlatform.values) {
          final rect = await _contentRect(
            tester,
            Size(width, 900),
            column,
            platform: platform,
          );
          final clear = AdaptiveMetrics.railClear(ios: platform.isIos);
          expect(rect.left, greaterThanOrEqualTo(clear), reason: '$width');
          expect(
            rect.right,
            lessThanOrEqualTo(width - clear),
            reason: '$width',
          );
        }
      }
    });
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
