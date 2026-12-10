import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, Scrollable, ScrollableState, TextInputAction, WidgetsApp;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// C121: a post feed (full post cards read in order) is ONE column at every
/// width. Each post feed screen is opened at the six tablet windows (the
/// iPad pill rail at 744, 834, 1133 and 1194; the Android docked rail at 800
/// and 1280) and every
/// item it lays out must share one left edge and be no wider than the web
/// card. A stream that goes back to columns fails the build.
class _Stream {
  const _Stream(this.name, this.path, this.item, {this.before});

  final String name;
  final String path;

  /// The part one item of the stream is drawn with.
  final Type item;

  /// Typed into Discover's search field before the stream is read.
  final String? before;
}

const List<_Stream> _streams = <_Stream>[_Stream('home feed', '/', FeedPost)];

const List<({String name, Size size, TargetPlatform platform})> _windows =
    <({String name, Size size, TargetPlatform platform})>[
      (name: 'iPad 744', size: Size(744, 1133), platform: TargetPlatform.iOS),
      (name: 'iPad 834', size: Size(834, 1194), platform: TargetPlatform.iOS),
      (name: 'iPad 1133', size: Size(1133, 744), platform: TargetPlatform.iOS),
      (name: 'iPad 1194', size: Size(1194, 834), platform: TargetPlatform.iOS),
      (
        name: 'Android 800',
        size: Size(800, 1280),
        platform: TargetPlatform.android,
      ),
      (
        name: 'Android 1280',
        size: Size(1280, 800),
        platform: TargetPlatform.android,
      ),
    ];

void main() {
  for (final window in _windows) {
    group(window.name, () {
      for (final stream in _streams) {
        testWidgets('${stream.name} is one column', (tester) async {
          debugDefaultTargetPlatformOverride = window.platform;
          WidgetsApp.debugAllowBannerOverride = false;
          try {
            useWindow(tester, window.size);
            await pumpBootedApp(
              tester,
              reducedMotion: true,
              authRepository: AuthRepositoryFake(
                initialSession: AuthRepositoryFake.seedSession,
              ),
              viewerPersona: ViewerPersona.designer,
              earningsRepository: EarningsRepositoryFake(
                viewer: ViewerPersona.designer.username,
                resolveDelay: Duration.zero,
              ),
            );
            if (stream.path != '/') {
              routerOf(tester).go(stream.path);
              await tester.pumpAndSettle();
            }
            final query = stream.before;
            if (query != null) {
              await tester.enterText(find.byType(EditableText).first, query);
              await tester.testTextInput.receiveAction(TextInputAction.search);
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull);
            // A post at the web card width stands taller than a landscape
            // window, so the list lays out one post at a time: read the feed
            // at the top and a screen at a time down it.
            final scroll = tester
                .state<ScrollableState>(
                  find
                      .ancestor(
                        of: find.byType(stream.item).first,
                        matching: find.byType(Scrollable),
                      )
                      .first,
                )
                .position;
            final tops = <double>{};
            final lefts = <double>{};
            var widest = 0.0;
            void read() {
              for (final element in find.byType(stream.item).evaluate()) {
                final box = element.renderObject! as RenderBox;
                final at = box.localToGlobal(Offset.zero);
                tops.add((at.dy + scroll.pixels).roundToDouble());
                lefts.add(at.dx.roundToDouble());
                widest = math.max(widest, box.size.width);
              }
            }

            read();
            for (var i = 0; i < 3; i++) {
              scroll.jumpTo(scroll.pixels + window.size.height * 0.8);
              await tester.pump();
              read();
            }
            expect(
              tops.length,
              greaterThan(1),
              reason:
                  '${stream.name} laid out ${tops.length} ${stream.item}; a '
                  'column check needs at least two',
            );
            expect(
              lefts.length,
              1,
              reason: '${stream.name} spans columns at ${window.name}: $lefts',
            );
            expect(
              widest,
              lessThanOrEqualTo(StreamLayout.maxWidth + 1),
              reason: '${stream.name} has an item wider than the web card',
            );
            // Home's side column stands beside the feed from 1024 only.
            expect(
              find.byType(HomeSideColumn),
              window.size.width >= FeedPageLayout.sideFrom
                  ? findsOneWidget
                  : findsNothing,
              reason: 'the side column at ${window.name}',
            );
          } finally {
            debugDefaultTargetPlatformOverride = null;
            WidgetsApp.debugAllowBannerOverride = true;
          }
        });
      }
    });
  }
}
