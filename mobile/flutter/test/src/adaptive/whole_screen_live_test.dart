import 'dart:async';

import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Scaffold, TextField, TextInputAction, WidgetsApp;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The C84 lock for Live, Runways and Events: every page fills the iPad
/// window in portrait and landscape (no blank band wider than the page
/// margin at either side), every Loading, Empty and Error state stands
/// centred in all the room beside the rail rather than in a phone column,
/// and every page lays out at 2x text.

enum _Mode { loaded, loading, empty, error }

Future<T> _one<T>(_Mode mode, Future<T> Function() loaded, T empty) =>
    switch (mode) {
      _Mode.loaded => loaded(),
      _Mode.loading => Completer<T>().future,
      _Mode.empty => Future<T>.value(empty),
      _Mode.error => Future<T>.error(StateError('offline')),
    };

class _Events extends EventRepositoryFake {
  _Events(this.mode, {this.status, super.viewer});

  final _Mode mode;
  final EventStatus? status;

  @override
  Future<List<Event>> events({String? fashionWeekId}) => _one(
    mode,
    () => super.events(fashionWeekId: fashionWeekId),
    <Event>[],
  );

  @override
  Future<List<FashionWeek>> fashionWeeks() =>
      _one(mode, super.fashionWeeks, <FashionWeek>[]);

  @override
  Future<Event> event(String id) async {
    if (id == 'missing') throw NotFoundError('gone');
    final e = await super.event(id);
    final s = status;
    if (s == null) return e;
    return Event(
      id: e.id,
      title: e.title,
      host: e.host,
      hostName: e.hostName,
      coverAsset: e.coverAsset,
      startsAt: e.startsAt,
      venue: e.venue,
      city: e.city,
      going: e.going,
      fashionWeekId: e.fashionWeekId,
      rsvp: e.rsvp,
      description: e.description,
      interested: e.interested,
      status: s,
      endsAt: e.startsAt.add(const Duration(hours: 3)),
      online: e.online,
      hostId: e.hostId,
      hostAvatarAsset: e.hostAvatarAsset,
      hostIsDesigner: e.hostIsDesigner,
      hostFollowed: e.hostFollowed,
      liveId: s == EventStatus.live ? 'live-ifeoma-fittings' : e.liveId,
      shareUrl: e.shareUrl,
      isHost: e.isHost,
    );
  }
}

class _Live extends LiveRepositoryFake {
  _Live(this.mode, {super.viewer});

  final _Mode mode;

  @override
  Future<List<LiveStream>> liveNow() =>
      _one(mode, super.liveNow, <LiveStream>[]);
}

class _LivePage {
  const _LivePage(
    this.name,
    this.path, {
    this.designer = false,
    this.mode = _Mode.loaded,
    this.status,
  });

  final String name;
  final String path;
  final bool designer;
  final _Mode mode;
  final EventStatus? status;
}

/// The pages of the family that fill the window.
const List<_LivePage> _pages = <_LivePage>[
  _LivePage('runways', '/runways'),
  _LivePage('events', '/events'),
  _LivePage('event', '/events/evt-bridal-runway'),
  _LivePage('event as its host', '/events/evt-bridal-runway', designer: true),
  _LivePage(
    'live event',
    '/events/evt-afw-showcase',
    status: EventStatus.live,
  ),
  _LivePage(
    'ended event',
    '/events/evt-afw-showcase',
    status: EventStatus.ended,
  ),
  _LivePage(
    'cancelled event',
    '/events/evt-afw-showcase',
    status: EventStatus.cancelled,
  ),
  _LivePage(
    'attendees',
    '/events/evt-bridal-runway/attendees',
    designer: true,
  ),
  _LivePage('new event', '/events/new', designer: true),
  _LivePage('new event gate', '/events/new'),
  _LivePage('fashion weeks', '/fashion-weeks'),
  _LivePage('fashion week', '/fashion-weeks/fw-afw-nigeria'),
  _LivePage('go live', '/live/go', designer: true),
  _LivePage('go live gate', '/live/go'),
  _LivePage(
    'broadcast',
    '/live/go/broadcast/live-ifeoma-fittings',
    designer: true,
  ),
  _LivePage(
    'summary',
    '/live/go/summary/live-ifeoma-fittings',
    designer: true,
  ),
  _LivePage('live viewer', '/live/live-ifeoma-fittings'),
  _LivePage('live not started', '/live/live-adaora-runway'),
  _LivePage('live ended', '/live/live-marchetti-replay'),
];

/// The states that stand centred under the page's header.
final List<_LivePage> _states = <_LivePage>[
  for (final path in <String>['/runways', '/events', '/fashion-weeks'])
    for (final mode in <_Mode>[_Mode.empty, _Mode.error])
      _LivePage('$path ${mode.name}', path, mode: mode),
  const _LivePage('missing event', '/events/missing'),
  const _LivePage('empty fashion week', '/fashion-weeks/fw-lagos-2027'),
];

/// The sizes the family is locked at: the foundation's three plus the
/// 11 inch iPad Air and the 12.9 inch iPad Pro in landscape.
const List<({String name, Size size})> _sizes = <({String name, Size size})>[
  ...wholeScreenSizes,
  (name: '820x1180', size: Size(820, 1180)),
  (name: '1180x820', size: Size(1180, 820)),
  (name: '1366x1024', size: Size(1366, 1024)),
];

Future<void> _open(
  WidgetTester tester,
  _LivePage page,
  Size size, {
  double textScale = 1,
}) async {
  useWindow(tester, size, textScale: textScale);
  // No debug banner over the right edge: it would read as content in
  // every right band. The tests run as the owner's iPad (iOS), so the rail
  // is the floating pill.
  WidgetsApp.debugAllowBannerOverride = false;
  addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
  final persona = page.designer
      ? ViewerPersona.designer
      : ViewerPersona.shopper;
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: persona,
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    eventRepository: _Events(
      page.mode,
      status: page.status,
      viewer: persona.username,
    ),
    liveRepository: _Live(page.mode, viewer: persona.username),
    overrides: <Override>[
      liveRoomPollProvider.overrideWithValue(Duration.zero),
    ],
  );
  routerOf(tester).go(page.path);
  await tester.pumpAndSettle();
  expect(
    routerOf(tester).routerDelegate.state.uri.path,
    page.path,
    reason: '${page.name} opened somewhere else',
  );
}

/// Fails when the state message is not centred on the page it belongs to,
/// or that page is narrower than the room beside the rail gives it (a
/// phone column): the whole room for a list, the room less the list pane
/// for a detail.
void _expectCentredState(WidgetTester tester, Size window, String name) {
  final message = find.byType(StateMessage);
  expect(message, findsOneWidget, reason: '$name shows no state');
  final rails = find.byType(AppSideRail);
  var start = 0.0;
  if (rails.evaluate().isNotEmpty) {
    final box = tester.renderObject<RenderBox>(rails.first);
    start = box.localToGlobal(Offset.zero).dx + box.size.width;
  }
  final room = window.width - start;
  final page = tester.getRect(
    find.ancestor(of: message, matching: find.byType(Scaffold)).first,
  );
  final inPane = find
      .ancestor(of: message, matching: find.byType(PaneBack))
      .evaluate()
      .isNotEmpty;
  final least =
      room -
      2 * AdaptiveMetrics.pageMargin(window.width) -
      (inPane ? kLiveListPane : 0);
  expect(
    page.width,
    greaterThanOrEqualTo(least),
    reason:
        '$name: the state sits in a ${page.width.round()} px page, '
        'narrower than the ${least.round()} px the window gives it',
  );
  final rect = tester.getRect(message);
  expect(
    (rect.center.dx - page.center.dx).abs(),
    lessThanOrEqualTo(1),
    reason:
        '$name: the state centres at x ${rect.center.dx.round()}, off its '
        'page centre (x ${page.center.dx.round()})',
  );
}

/// A widget test on the iPad platform.
void _iosTest(String description, WidgetTesterCallback callback) =>
    testWidgets(
      description,
      callback,
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

void main() {
  group('the family takes region frames on the iPad', () {
    test('every page lays itself out; the forms and lives hide the rail', () {
      for (final path in <String>[
        '/runways',
        '/events',
        '/events/x',
        '/events/x/attendees',
        '/events/new',
        '/fashion-weeks',
        '/fashion-weeks/x',
        '/live/go',
        '/live/go/broadcast/x',
        '/live/go/summary/x',
        '/live/x',
      ]) {
        for (final windowClass in <WindowClass>[
          WindowClass.medium,
          WindowClass.expanded,
        ]) {
          expect(
            adaptiveSpecFor(path, windowClass).kind,
            AdaptiveFrameKind.region,
            reason: '$path at $windowClass',
          );
        }
      }
      expect(adaptiveSpecFor('/events/new', WindowClass.medium).rail, isFalse);
      expect(adaptiveSpecFor('/runways', WindowClass.medium).rail, isTrue);
      expect(adaptiveSpecFor('/live/x', WindowClass.medium).immersive, isTrue);
      expect(adaptiveSpecFor('/runways', WindowClass.compact).rail, isFalse);
    });
  });

  for (final size in _sizes) {
    group(size.name, () {
      for (final page in _pages) {
        _iosTest('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          await expectWholeScreen(tester, reason: page.name);
        });

        _iosTest('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }
      for (final state in _states) {
        _iosTest('${state.name} stands centred beside the rail', (
          tester,
        ) async {
          await _open(tester, state, size.size);
          expect(tester.takeException(), isNull);
          _expectCentredState(tester, size.size, state.name);
        });
      }
    });
  }

  _iosTest('the live viewer keeps its 9:16 card beside the chat pane', (
    tester,
  ) async {
    await _open(
      tester,
      const _LivePage('live viewer', '/live/live-ifeoma-fittings'),
      const Size(1133, 744),
    );
    final card = tester.getRect(find.byKey(LiveStage.cardKey));
    final pane = tester.getRect(find.byKey(LiveStage.paneKey));
    expect(card.width / card.height, closeTo(9 / 16, 0.01));
    expect(pane.left, greaterThan(card.right));
    expect(pane.right, closeTo(1133 - AdaptiveMetrics.pageMargin(1133), 1));
  });

  _iosTest('a row opens beside the list; the list stays on the left', (
    tester,
  ) async {
    await _open(
      tester,
      const _LivePage('events', '/events'),
      const Size(1133, 744),
    );
    expect(find.byType(EventHeaderInfo), findsOneWidget);
    final row = find.byType(EventCard).last;
    final title = tester.widget<EventCard>(row).title;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(routerOf(tester).routerDelegate.state.uri.path, '/events');
    final info = tester.widget<EventHeaderInfo>(find.byType(EventHeaderInfo));
    expect(info.title, title);
    expect(tester.getRect(row).right, lessThan(500));
  });

  _iosTest('a medium window opens an event as its own page', (
    tester,
  ) async {
    await _open(
      tester,
      const _LivePage('events', '/events'),
      const Size(744, 1133),
    );
    expect(find.byType(EventHeaderInfo), findsNothing);
    await tester.tap(find.byType(EventCard).last);
    await tester.pumpAndSettle();
    expect(
      routerOf(tester).routerDelegate.state.uri.path,
      startsWith('/events/'),
    );
    expect(find.byType(EventHeaderInfo), findsOneWidget);
  });

  _iosTest('a comment sent from the pane lands in the chat', (
    tester,
  ) async {
    await _open(
      tester,
      const _LivePage('live viewer', '/live/live-ifeoma-fittings'),
      const Size(1366, 1024),
    );
    await tester.enterText(find.byType(TextField), 'Gorgeous');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(LiveStage.paneKey),
        matching: find.text('Gorgeous'),
      ),
      findsOneWidget,
    );
  });
}
