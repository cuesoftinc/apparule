import 'dart:ui' show Size;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/designer_row.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_list_card.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, TextInputAction, WidgetsApp;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// C121: a stream read in order is ONE column at every width. Each stream
/// screen is opened at the six tablet windows (the iPad pill rail at 744,
/// 834, 1133 and 1194; the Android docked rail at 800 and 1280) and every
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

const List<_Stream> _streams = <_Stream>[
  _Stream('home feed', '/', FeedPost),
  _Stream('discover designers', '/discover', DesignerRow, before: 'a'),
  _Stream('event attendees', '/events/evt-bridal-runway/attendees', PersonRow),
  _Stream('fashion week', '/fashion-weeks/fw-afw-nigeria', EventRowCard),
  _Stream('fashion weeks', '/fashion-weeks', FashionWeekListCard),
  _Stream('events', '/events', EventCard),
  _Stream('runways', '/runways', FashionWeekListCard),
];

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
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            WidgetsApp.debugAllowBannerOverride = true;
          });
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
          final items = find.byType(stream.item).hitTestable();
          final count = items.evaluate().length;
          expect(
            count,
            greaterThan(1),
            reason:
                '${stream.name} laid out $count ${stream.item}; a '
                'column check needs at least two',
          );
          final lefts = <double>{
            for (var i = 0; i < count; i++)
              tester.getTopLeft(items.at(i)).dx.roundToDouble(),
          };
          expect(
            lefts.length,
            1,
            reason: '${stream.name} spans columns at ${window.name}: $lefts',
          );
          for (var i = 0; i < count; i++) {
            expect(
              tester.getSize(items.at(i)).width,
              lessThanOrEqualTo(StreamLayout.maxWidth + 1),
              reason: '${stream.name} item $i is wider than the web card',
            );
          }
        });
      }
    });
  }
}
