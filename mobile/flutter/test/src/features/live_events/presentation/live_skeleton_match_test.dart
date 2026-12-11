import 'dart:async';

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import 'live_stubs.dart';

/// R34 and R35 on the live lists: Runways, Fashion Weeks, a Fashion Week,
/// and Events keep one 3:4 portrait shape on a phone and on the iPad at 744
/// and 1024, and each loading layout puts its tiles, cards and rows where
/// and at the size the loaded page does, in the same columns.
const List<Size> _windows = <Size>[
  Size(393, 2400),
  Size(744, 2400),
  Size(1024, 2400),
];

/// A caption's line height (13 px type on an 18 line).
const double _captionLine = 18;

const double _tolerance = 1;

/// The streams and events wait on [gate] until it completes.
class _GatedLive extends StubLive {
  _GatedLive(this.gate);

  final Completer<void> gate;

  @override
  Future<List<LiveStream>> liveNow() async {
    await gate.future;
    return super.liveNow();
  }
}

class _GatedEvents extends StubEvents {
  _GatedEvents(this.gate);

  final Completer<void> gate;

  @override
  Future<List<Event>> events({String? fashionWeekId}) async {
    await gate.future;
    // Every seeded event belongs to the week asked for.
    return list;
  }

  @override
  Future<List<FashionWeek>> fashionWeeks() async {
    await gate.future;
    return super.fashionWeeks();
  }

  @override
  Future<FashionWeek> fashionWeek(String id) async {
    await gate.future;
    return super.fashionWeek(id);
  }
}

/// Pumps [screen] on a [size] window with its data held, so it shows its
/// loading layout; the returned function then lets the data through.
Future<Future<void> Function()> _pumpHeld(
  WidgetTester tester,
  Widget screen,
  Size size, {
  required void Function(StubLive live, StubEvents events) seed,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final gate = Completer<void>();
  final live = _GatedLive(gate);
  final events = _GatedEvents(gate);
  seed(live, events);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    earningsRepository: EarningsRepositoryFake(
      viewer: ViewerPersona.shopper.username,
      resolveDelay: Duration.zero,
    ),
    liveRepository: live,
    eventRepository: events,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return () async {
    gate.complete();
    await tester.pumpAndSettle();
  };
}

/// The rects of every widget [finder] finds, in reading order.
List<Rect> _rects(WidgetTester tester, Finder finder) {
  final rects =
      <Rect>[
        for (var i = 0; i < finder.evaluate().length; i++)
          tester.getRect(finder.at(i)),
      ]..sort(
        (a, b) => (a.top - b.top).abs() > _tolerance
            ? a.top.compareTo(b.top)
            : a.left.compareTo(b.left),
      );
  return rects;
}

/// The cover of each card: the first AspectRatio below it.
List<Rect> _covers(WidgetTester tester, Finder cards) => _rects(
  tester,
  find.descendant(of: cards, matching: find.byType(AspectRatio)),
);

/// How many of [rects] stand in the first row.
int _columns(List<Rect> rects) =>
    rects.where((r) => (r.top - rects.first.top).abs() < _tolerance).length;

void _expectPortrait(List<Rect> rects, String reason) {
  expect(rects, isNotEmpty, reason: '$reason: read something');
  for (final r in rects) {
    expect(r.width / r.height, closeTo(3 / 4, 0.005), reason: '$reason: 3:4');
  }
}

void _expectSame(
  Rect loaded,
  Rect skeleton,
  String reason, {
  bool top = true,
  double heightSlack = _tolerance,
}) {
  expect(
    skeleton.left,
    closeTo(loaded.left, _tolerance),
    reason: '$reason left',
  );
  if (top) {
    expect(
      skeleton.top,
      closeTo(loaded.top, _tolerance),
      reason: '$reason top',
    );
  }
  expect(
    skeleton.width,
    closeTo(loaded.width, _tolerance),
    reason: '$reason width',
  );
  expect(
    skeleton.height,
    closeTo(loaded.height, heightSlack),
    reason: '$reason height',
  );
}

String _name(Size size) => '${size.width.toInt()}';

/// A week whose name stands on one line in the narrowest card.
FashionWeek _week(String id) => FashionWeek(
  id: id,
  name: 'Lagos Week',
  city: 'Lagos',
  country: 'Nigeria',
  first: DateTime(2999, 12, 12),
  last: DateTime(2999, 12, 13),
  coverAsset: '',
);

void main() {
  for (final size in _windows) {
    final phone = size.width < 600;
    group('live lists at ${_name(size)}', () {
      testWidgets('Runways loading matches the loaded tiles and week cards', (
        tester,
      ) async {
        final load = await _pumpHeld(
          tester,
          const RunwaysScreen(),
          size,
          seed: (live, events) {
            live.streams = <LiveStream>[
              aStream('a'),
              if (phone) aStream('a2'),
              aStream('b', state: LiveState.upcoming, startsAt: day),
              aStream('c', state: LiveState.replay),
            ];
            events.weeks = <FashionWeek>[_week('one'), _week('two')];
          },
        );
        final skeletonTiles = _rects(tester, find.byType(LiveTileSkeleton));
        final skeletonWeeks = _covers(
          tester,
          find.byType(FashionWeekCardSkeleton),
        );
        await load();
        final tiles = _rects(tester, find.byType(LiveTile));
        final weeks = _covers(tester, find.byType(FashionWeekCard));
        _expectPortrait(skeletonTiles, 'skeleton tiles');
        _expectPortrait(tiles, 'tiles');
        _expectPortrait(skeletonWeeks, 'skeleton week covers');
        _expectPortrait(weeks, 'week covers');
        for (var i = 0; i < skeletonTiles.length; i++) {
          _expectSame(tiles[i], skeletonTiles[i], 'tile $i');
        }
        expect(
          _columns(skeletonTiles),
          _columns(tiles),
          reason: 'tile columns',
        );
        expect(skeletonWeeks.length, weeks.length, reason: 'week count');
        for (var i = 0; i < weeks.length; i++) {
          // A phone page stacks every section above the weeks, however many
          // the data has, so only the weeks' sizes and sides are compared.
          _expectSame(
            weeks[i],
            skeletonWeeks[i],
            'week cover $i',
            top: !phone,
          );
        }
        expect(
          _columns(skeletonWeeks),
          _columns(weeks),
          reason: 'week columns',
        );
      });

      testWidgets('Fashion Weeks loading matches the loaded week cards', (
        tester,
      ) async {
        final load = await _pumpHeld(
          tester,
          const FashionWeeksScreen(),
          size,
          seed: (live, events) => events.weeks = <FashionWeek>[
            for (var i = 0; i < 6; i++) _week('w$i'),
          ],
        );
        final skeleton = _covers(tester, find.byType(FashionWeekCardSkeleton));
        await load();
        final loaded = _covers(tester, find.byType(FashionWeekCard));
        _expectPortrait(skeleton, 'skeleton week covers');
        _expectPortrait(loaded, 'week covers');
        expect(_columns(skeleton), _columns(loaded), reason: 'columns');
        final shared = loaded.length < skeleton.length
            ? loaded.length
            : skeleton.length;
        for (var i = 0; i < shared; i++) {
          _expectSame(loaded[i], skeleton[i], 'week cover $i');
        }
      });

      testWidgets('a Fashion Week loading matches its loaded card', (
        tester,
      ) async {
        final load = await _pumpHeld(
          tester,
          const FashionWeekScreen(id: 'one'),
          size,
          seed: (live, events) {
            events
              ..weeks = <FashionWeek>[_week('one')]
              ..list = <Event>[event('e1')];
            live.streams = <LiveStream>[aStream('a', eventId: 'e1')];
          },
        );
        final skeleton = _covers(tester, find.byType(FashionWeekCardSkeleton));
        final skeletonTiles = _rects(tester, find.byType(LiveTileSkeleton));
        await load();
        final loaded = _covers(tester, find.byType(FashionWeekCard));
        final tiles = _rects(tester, find.byType(LiveTile));
        _expectPortrait(skeleton, 'skeleton week cover');
        _expectPortrait(loaded, 'week cover');
        _expectSame(loaded.single, skeleton.single, 'week cover');
        _expectPortrait(tiles, 'tiles');
        _expectSame(tiles.first, skeletonTiles.first, 'first tile');
      });

      testWidgets('Events loading matches the loaded card and rows', (
        tester,
      ) async {
        final load = await _pumpHeld(
          tester,
          const EventsScreen(),
          size,
          seed: (live, events) => events.list = <Event>[
            for (var i = 0; i < 8; i++)
              event('e$i', startsAt: day.add(Duration(days: i))),
          ],
        );
        final skeletonCard = _covers(tester, find.byType(EventCardSkeleton));
        final skeletonRows = _rects(tester, find.byType(EventRowSkeleton));
        await load();
        final cards = find.byWidgetPredicate(
          (w) => w is EventCard && w.layout == EventCardLayout.large,
        );
        final rows = find.byWidgetPredicate(
          (w) => w is EventCard && w.layout == EventCardLayout.row,
        );
        final loadedCard = _covers(tester, cards);
        final loadedRows = _rects(tester, rows);
        _expectPortrait(skeletonCard, 'skeleton event card cover');
        _expectPortrait(loadedCard, 'event card cover');
        _expectSame(loadedCard.single, skeletonCard.single, 'event card cover');
        expect(
          _columns(skeletonRows),
          _columns(loadedRows),
          reason: 'row columns',
        );
        // A row's meta line wraps by its content in a narrow column, so the
        // height may differ by that one caption line.
        _expectSame(
          loadedRows.first,
          skeletonRows.first,
          'first row',
          heightSlack: _captionLine + _tolerance,
        );
      });
    });
  }
}
