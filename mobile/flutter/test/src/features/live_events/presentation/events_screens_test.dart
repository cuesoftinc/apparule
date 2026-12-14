import 'package:apparule/src/core/data/height_unit_controller.dart'
    show deviceRegionProvider;
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_app.dart';
import 'live_stubs.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  StubLive live,
  StubEvents events, {
  bool designer = false,
  bool settle = true,
  DateTime? now,
  SafetyRepositoryFake? safety,
  Capabilities? capabilities,
  SignedInViewer? viewer,
  String? region,
}) async {
  tester.view
    ..physicalSize = const Size(393, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    earningsRepository: EarningsRepositoryFake(
      viewer: designer
          ? ViewerPersona.designer.username
          : ViewerPersona.shopper.username,
      resolveDelay: Duration.zero,
    ),
    liveRepository: live,
    eventRepository: events,
    safetyRepository: safety,
    signedInViewer: viewer,
    overrides: <Override>[
      if (capabilities != null) capabilitiesAre(capabilities),
      if (region != null) deviceRegionProvider.overrideWithValue(region),
      if (now != null)
        clockProvider.overrideWith(
          (ref) =>
              () => now,
        ),
    ],
  );
  if (settle) await tester.pumpAndSettle();
}

void main() {
  group('Runways', () {
    testWidgets('lists live, upcoming and replay tiles and the weeks', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream('a'),
          aStream('b', state: LiveState.upcoming, startsAt: day),
          aStream('c', state: LiveState.replay),
        ];
      final events = StubEvents()..weeks = <FashionWeek>[week('one')];
      await _pump(tester, const RunwaysScreen(), live, events);
      expect(find.text('Runways'), findsOneWidget);
      expect(find.text('Live Now'), findsWidgets);
      expect(find.text('Upcoming'), findsWidgets);
      expect(find.text('Replays'), findsWidgets);
      expect(find.text('Fashion Weeks'), findsOneWidget);
      expect(find.text('Africa Fashion Week one'), findsOneWidget);
      expect(find.text('Ankara Fittings Live'), findsNWidgets(3));
    });

    testWidgets('with live off there is no Live Now or Upcoming chip', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream('a'),
          aStream('b', state: LiveState.upcoming, startsAt: day),
          aStream('c', state: LiveState.replay),
        ];
      await _pump(
        tester,
        const RunwaysScreen(),
        live,
        StubEvents(),
        capabilities: const Capabilities(live: false),
      );
      expect(tester.widget<ChipRow>(find.byType(ChipRow)).labels, <String>[
        'All',
        'Replays',
      ]);
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
    });

    testWidgets('a chip narrows the page to one kind of stream', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream('a'),
          aStream('c', state: LiveState.replay),
        ];
      await _pump(tester, const RunwaysScreen(), live, StubEvents());
      expect(find.text('Ankara Fittings Live'), findsNWidgets(2));
      await tester.drag(find.byType(ChipRow), const Offset(-150, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replays').first);
      await tester.pumpAndSettle();
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
      expect(find.text('Fashion Weeks'), findsNothing);
    });

    testWidgets('nothing live and no weeks is the empty state', (tester) async {
      await _pump(tester, const RunwaysScreen(), StubLive(), StubEvents());
      expect(find.text('No runways right now'), findsOneWidget);
      expect(find.text('Browse Fashion Weeks'), findsOneWidget);
    });

    testWidgets('a failed load says so and Try Again reads again', (
      tester,
    ) async {
      final live = StubLive()..listError = StateError('offline');
      await _pump(tester, const RunwaysScreen(), live, StubEvents());
      expect(find.text('Couldn’t load runways'), findsOneWidget);
      live
        ..listError = null
        ..streams = <LiveStream>[aStream('a')];
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load runways'), findsNothing);
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
    });

    testWidgets('loading draws a skeleton, not the empty state', (
      tester,
    ) async {
      await _pump(
        tester,
        const RunwaysScreen(),
        StubLive(),
        StubEvents(),
        settle: false,
      );
      expect(find.text('No runways right now'), findsNothing);
      await tester.pumpAndSettle();
    });
  });

  group('Fashion Weeks', () {
    testWidgets('a card per week, filters by country and the dates note', (
      tester,
    ) async {
      final events = StubEvents()
        ..weeks = <FashionWeek>[week('one'), week('two', country: 'Ghana')];
      await _pump(tester, const FashionWeeksScreen(), StubLive(), events);
      expect(find.text('Fashion Weeks'), findsOneWidget);
      expect(find.text('Africa Fashion Week one'), findsOneWidget);
      expect(find.text('Africa Fashion Week two'), findsOneWidget);
      expect(
        find.text('Dates come from each organiser’s public calendar.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Ghana'));
      await tester.pumpAndSettle();
      expect(find.text('Africa Fashion Week one'), findsNothing);
      expect(find.text('Africa Fashion Week two'), findsOneWidget);
    });

    testWidgets('no weeks and a failed load have their states', (tester) async {
      final events = StubEvents();
      await _pump(tester, const FashionWeeksScreen(), StubLive(), events);
      expect(find.text('No fashion weeks listed yet'), findsOneWidget);
      events.weeksError = StateError('offline');
      await _pump(tester, const FashionWeeksScreen(), StubLive(), events);
      expect(find.text('Couldn’t load fashion weeks'), findsOneWidget);
    });
  });

  group('Fashion Week', () {
    testWidgets('shows the week, its runways and its events', (tester) async {
      final events = StubEvents()
        ..weeks = <FashionWeek>[week('one')]
        ..list = <Event>[
          Event(
            id: 'e1',
            title: 'Designers Pop-Up',
            host: 'kola',
            hostName: 'Kola Studio',
            coverAsset: '',
            startsAt: day,
            venue: 'Eko Hotel',
            city: 'Lagos',
            going: 128,
            fashionWeekId: 'one',
          ),
        ];
      final live = StubLive()
        ..streams = <LiveStream>[aStream('a', eventId: 'e1')];
      await _pump(tester, const FashionWeekScreen(id: 'one'), live, events);
      expect(find.text('Africa Fashion Week one'), findsOneWidget);
      expect(find.text('1 runway · 1 event'), findsOneWidget);
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
      expect(find.text('Designers Pop-Up'), findsOneWidget);
    });

    testWidgets('a week strip sits under the caption and opens full screen', (
      tester,
    ) async {
      final plain = week('one');
      final events = StubEvents()
        ..weeks = <FashionWeek>[
          FashionWeek(
            id: plain.id,
            name: plain.name,
            city: plain.city,
            first: plain.first,
            last: plain.last,
            coverAsset: '',
            pictures: const <FashionWeekPicture>[
              FashionWeekPicture(
                kind: FashionWeekPictureKind.runway,
                url: '/social/looks/aisha-embroidered-kaftan.jpg',
              ),
              FashionWeekPicture(
                kind: FashionWeekPictureKind.frontRow,
                url: '/social/looks/adaora-velvet-cape.jpg',
              ),
              FashionWeekPicture(
                kind: FashionWeekPictureKind.pit,
                url: '/social/looks/adaora-corset-gown.jpg',
              ),
              FashionWeekPicture(
                kind: FashionWeekPictureKind.backstage,
                url: '/social/looks/adaora-lace-aso-ebi.jpg',
              ),
            ],
          ),
        ];
      await _pump(
        tester,
        const FashionWeekScreen(id: 'one'),
        StubLive(),
        events,
      );
      final names = <String>[
        'The Runway',
        'Front Row',
        'Photographers’ Pit',
        'Backstage',
      ];
      for (final name in names) {
        expect(find.bySemanticsLabel(name), findsOneWidget);
      }
      // One 3:4 shape for every thumbnail, in strip order, under the caption.
      final sizes = <Size>[
        for (final name in names) tester.getSize(find.bySemanticsLabel(name)),
      ];
      for (final size in sizes) {
        expect(size.width / size.height, closeTo(3 / 4, 0.02));
        expect(size.width, sizes.first.width);
      }
      expect(
        tester.getTopLeft(find.bySemanticsLabel('The Runway')).dy,
        greaterThan(
          tester.getBottomLeft(find.text('Africa Fashion Week one')).dy,
        ),
      );
      expect(
        tester.getTopLeft(find.bySemanticsLabel('Backstage')).dx,
        greaterThan(tester.getTopLeft(find.bySemanticsLabel('The Runway')).dx),
      );
      await tester.tap(find.bySemanticsLabel('Front Row'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 4'), findsOneWidget);
    });

    testWidgets('a week without pictures draws no strip', (tester) async {
      final events = StubEvents()..weeks = <FashionWeek>[week('one')];
      await _pump(
        tester,
        const FashionWeekScreen(id: 'one'),
        StubLive(),
        events,
      );
      expect(find.bySemanticsLabel('Show Pictures'), findsNothing);
      expect(find.bySemanticsLabel('The Runway'), findsNothing);
    });

    testWidgets('a week with nothing says so', (tester) async {
      final events = StubEvents()..weeks = <FashionWeek>[week('one')];
      await _pump(
        tester,
        const FashionWeekScreen(id: 'one'),
        StubLive(),
        events,
      );
      expect(find.text('No runways or events yet'), findsOneWidget);
    });

    testWidgets('an unknown week is not found', (tester) async {
      await _pump(
        tester,
        const FashionWeekScreen(id: 'nope'),
        StubLive(),
        StubEvents(),
      );
      expect(find.text('Couldn’t load this fashion week'), findsOneWidget);
    });
  });

  group('Events', () {
    testWidgets('the next event is large with RSVP; Host is for designers', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[
          event('e1'),
          event(
            'e2',
            city: 'Abuja',
            startsAt: day.add(const Duration(days: 8)),
          ),
        ];
      await _pump(tester, const EventsScreen(), StubLive(), events);
      expect(find.text('Night Market e1'), findsOneWidget);
      expect(find.text('Night Market e2'), findsOneWidget);
      expect(find.text('128 going'), findsNWidgets(2));
      expect(find.text('Interested'), findsOneWidget);
      expect(find.text('Host'), findsNothing);
      await tester.tap(find.text('Going'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('rsvp e1 going'));
      await _pump(
        tester,
        const EventsScreen(),
        StubLive(),
        events,
        designer: true,
      );
      expect(find.text('Host'), findsOneWidget);
    });

    // events.go eventStaffOrDesigner: staff host events without a designer
    // profile.
    testWidgets('a staff account sees Host', (tester) async {
      await _pump(
        tester,
        const EventsScreen(),
        StubLive(),
        StubEvents()..list = <Event>[event('e1')],
        viewer: _viewer(designer: false, staff: true),
      );
      expect(find.text('Host'), findsOneWidget);
    });

    testWidgets('a city chip filters and an empty filter can be cleared', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[event('e1'), event('e2', city: 'Abuja')];
      await _pump(tester, const EventsScreen(), StubLive(), events);
      await tester.tap(find.text('Abuja'));
      await tester.pumpAndSettle();
      expect(find.text('Night Market e1'), findsNothing);
      expect(find.text('Night Market e2'), findsOneWidget);
      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();
      expect(find.text('No events match'), findsOneWidget);
      await tester.tap(find.text('Clear Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Night Market e1'), findsOneWidget);
    });

    testWidgets('no events and a failed load have their states', (
      tester,
    ) async {
      final events = StubEvents();
      await _pump(tester, const EventsScreen(), StubLive(), events);
      expect(find.text('No events yet'), findsOneWidget);
      events.listError = StateError('offline');
      await _pump(tester, const EventsScreen(), StubLive(), events);
      expect(find.text('Couldn’t load events'), findsOneWidget);
    });
  });

  group('Event', () {
    testWidgets('an upcoming event shows the page and RSVPs', (tester) async {
      final events = StubEvents()..list = <Event>[event('e1')];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('Night Market e1'), findsOneWidget);
      expect(find.text('Hosted by Kola Studio'), findsOneWidget);
      expect(find.text('128 going · 342 interested'), findsOneWidget);
      expect(find.text('Landmark Centre, Lagos'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
      expect(find.text('Add to Calendar'), findsOneWidget);
      await tester.tap(find.text('Going'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('rsvp e1 going'));
    });

    testWidgets('the ⋯ control reports the event, the host has none', (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('e1')];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const EventScreen(id: 'e1'),
        StubLive(),
        events,
        safety: safety,
      );
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam or scam'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Submit Report'));
      await tester.pumpAndSettle();
      expect(safety.filedReports.single.subject.kind, ReportSubjectKind.event);
      expect(safety.filedReports.single.subject.id, 'e1');

      final own = StubEvents()..list = <Event>[event('e2', isHost: true)];
      await _pump(tester, const EventScreen(id: 'e2'), StubLive(), own);
      expect(find.bySemanticsLabel('More'), findsNothing);
    });

    testWidgets('with live off a live event offers the other events', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', status: EventStatus.live, liveId: 's1')];
      await _pump(
        tester,
        const EventScreen(id: 'e1'),
        StubLive(),
        events,
        capabilities: const Capabilities(live: false),
      );
      expect(find.text('Watch Live'), findsNothing);
      expect(find.text('Live now'), findsNothing);
      expect(find.textContaining('Live now'), findsNothing);
      expect(find.text('Find Other Events'), findsOneWidget);
    });

    testWidgets('a live event offers Watch Live', (tester) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', status: EventStatus.live, liveId: 's1')];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('Watch Live'), findsOneWidget);
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('Going'), findsNothing);
    });

    testWidgets('an ended event offers Watch Replay and counts who went', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', status: EventStatus.ended)];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('This event has ended'), findsOneWidget);
      expect(find.text('Watch Replay'), findsOneWidget);
      expect(find.text('128 went'), findsOneWidget);
    });

    testWidgets('a cancelled event says so and finds other events', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', status: EventStatus.cancelled)];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('This event was cancelled'), findsOneWidget);
      expect(find.text('Find Other Events'), findsOneWidget);
      expect(find.text('128 had said going'), findsOneWidget);
    });

    testWidgets('a cancelled staff event with no host names nobody', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[
          event('e1', status: EventStatus.cancelled, host: '', hostName: ''),
        ];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(
        find.text('Everyone who said Going is told it was cancelled.'),
        findsOneWidget,
      );
      expect(find.textContaining('cancelled it.'), findsNothing);
    });

    testWidgets('the host sees See Attendees in place of the RSVP', (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('e1', isHost: true)];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('See Attendees'), findsOneWidget);
      expect(find.text('Interested'), findsNothing);
    });

    testWidgets('a ticket holder of an event that shows its guest list sees '
        'the Guest List row; no one else does', (tester) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', canSeeGuestList: true)];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('Guest List'), findsOneWidget);
      expect(find.text('128'), findsWidgets);

      for (final hidden in <Event>[
        event('e1'),
        event('e1', isHost: true, canSeeGuestList: true),
        event('e1', canSeeGuestList: true, status: EventStatus.cancelled),
      ]) {
        final other = StubEvents()..list = <Event>[hidden];
        await _pump(tester, const EventScreen(id: 'e1'), StubLive(), other);
        expect(find.text('Guest List'), findsNothing);
      }
    });

    test('the Guest List row follows can_see_guest_list', () {
      expect(showsGuestListRow(event('a', canSeeGuestList: true)), isTrue);
      expect(showsGuestListRow(event('a')), isFalse);
      expect(
        showsGuestListRow(event('a', isHost: true, canSeeGuestList: true)),
        isFalse,
      );
    });

    testWidgets('a missing event and a failed load have their states', (
      tester,
    ) async {
      final events = StubEvents()..oneError = NotFoundError('gone');
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('This event isn’t available'), findsOneWidget);
      events.oneError = StateError('offline');
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      expect(find.text('Couldn’t load this event'), findsOneWidget);
    });

    testWidgets('a failed RSVP puts the pills back and toasts', (tester) async {
      final events = StubEvents()..list = <Event>[event('e1')];
      await _pump(tester, const EventScreen(id: 'e1'), StubLive(), events);
      events
        ..oneError = null
        ..list = <Event>[];
      await tester.tap(find.text('Interested'));
      await tester.pumpAndSettle();
      expect(find.text('Something went wrong — try again.'), findsOneWidget);
    });
  });

  group('Event Create', () {
    testWidgets('a shopper is told events are for designers', (tester) async {
      await _pump(tester, const EventCreateScreen(), StubLive(), StubEvents());
      expect(
        find.text('Events are for organisers and designers'),
        findsOneWidget,
      );
      expect(find.text('Publish Event'), findsNothing);
    });

    testWidgets('an empty name says what to fix and keeps the form', (
      tester,
    ) async {
      final events = StubEvents();
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        designer: true,
      );
      await tester.tap(find.text('Publish Event'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Add an event name'), findsWidgets);
      expect(events.calls.where((c) => c.startsWith('create')), isEmpty);
    });

    testWidgets('a staff account with no designer profile gets the form', (
      tester,
    ) async {
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        StubEvents(),
        viewer: _viewer(designer: false, staff: true),
      );
      expect(
        find.text('Events are for organisers and designers'),
        findsNothing,
      );
      expect(find.text('Publish Event'), findsOneWidget);
      expect(find.text('Location'), findsOneWidget);
    });

    // events.go checkEventWrite (D72): a host designer under 18 sets no
    // venue, so the event is online.
    testWidgets('a designer under 18 publishes an online event', (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true, adult: false),
        now: DateTime(2026, 12, 6, 12),
      );
      expect(
        find.text(
          'Events by accounts under 18 are held online, with no venue.',
        ),
        findsOneWidget,
      );
      expect(find.byType(EditableText), findsOneWidget);
      await tester.enterText(find.byType(EditableText).at(0), 'Ankara Night');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(events.calls, contains('create Ankara Night'));
      expect(events.created!['online'], isTrue);
      expect(events.created!['venue'], '');
      expect(events.created!['country'], '');
    });

    testWidgets('the date starts tomorrow once the default time has passed', (
      tester,
    ) async {
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        StubEvents(),
        viewer: _viewer(designer: true),
        now: DateTime(2026, 12, 6, 20),
      );
      expect(find.text('Mon 7 Dec'), findsOneWidget);
    });

    testWidgets('Back asks before it drops what was typed', (tester) async {
      final events = StubEvents();
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true),
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Ankara Night');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Back').first);
      await tester.pumpAndSettle();
      expect(find.text('Discard this event?'), findsOneWidget);
      expect(find.text('Ankara Night'), findsOneWidget);
    });

    testWidgets('a venue with no city says what to fix and keeps the form', (
      tester,
    ) async {
      final events = StubEvents();
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true),
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Ankara Night');
      await tester.enterText(find.byType(EditableText).at(1), 'Landmark');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pumpAndSettle();
      expect(
        find.text('Add the venue and city, separated by a comma.'),
        findsWidgets,
      );
      expect(events.calls.where((c) => c.startsWith('create')), isEmpty);
      expect(find.text('Landmark'), findsOneWidget);
    });

    testWidgets("an adult's venue carries the account's own country", (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true),
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Kente Night');
      await tester.enterText(find.byType(EditableText).at(1), 'Hall 2, Accra');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(events.created!['online'], isFalse);
      expect(events.created!['venue'], 'Hall 2');
      expect(events.created!['city'], 'Accra');
      expect(events.created!['country'], 'GH');
    });

    testWidgets("with no profile country the venue takes the phone's region", (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true, country: ''),
        region: 'KE',
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Kitenge Night');
      await tester.enterText(
        find.byType(EditableText).at(1),
        'Sarit Centre, Nairobi',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(events.created!['online'], isFalse);
      expect(events.created!['country'], 'KE');
    });

    testWidgets("the account's own country wins over the phone's region", (
      tester,
    ) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        viewer: _viewer(designer: true),
        region: 'KE',
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Kente Night');
      await tester.enterText(find.byType(EditableText).at(1), 'Hall 2, Accra');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(events.created!['country'], 'GH');
    });

    testWidgets('a valid form publishes the event', (tester) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(
        tester,
        const EventCreateScreen(),
        StubLive(),
        events,
        designer: true,
        // The form starts at 19:00 today, so the clock is pinned before it.
        now: DateTime(2026, 12, 6, 12),
      );
      await tester.enterText(find.byType(EditableText).at(0), 'Ankara Night');
      await tester.enterText(
        find.byType(EditableText).at(1),
        'Landmark Centre, Lagos',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Event'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(events.calls, contains('create Ankara Night'));
      expect(events.created!['venue'], 'Landmark Centre');
      expect(events.created!['city'], 'Lagos');
    });
  });

  group('Event Attendees', () {
    testWidgets('lists the going guests and switches to interested', (
      tester,
    ) async {
      final events = StubEvents()
        ..going = <EventAttendee>[
          guest('chidi'),
          guest('nneka', designer: true),
        ]
        ..interested = <EventAttendee>[guest('tunde', going: false)];
      await _pump(
        tester,
        const EventAttendeesScreen(id: 'e1'),
        StubLive(),
        events,
      );
      expect(find.text('Going 2'), findsOneWidget);
      expect(find.text('Interested 1'), findsOneWidget);
      expect(find.text('Name chidi'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      await tester.tap(find.text('Interested 1'));
      await tester.pumpAndSettle();
      expect(find.text('Name tunde'), findsOneWidget);
      expect(find.text('Name chidi'), findsNothing);
    });

    testWidgets('a guest reads names without Follow buttons', (tester) async {
      final events = StubEvents()
        ..list = <Event>[event('e1', canSeeGuestList: true)]
        ..going = <EventAttendee>[guest('nneka', designer: true)];
      await _pump(
        tester,
        const EventAttendeesScreen(id: 'e1'),
        StubLive(),
        events,
      );
      expect(find.text('Name nneka'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
    });

    testWidgets('no one yet and a failed load have their states', (
      tester,
    ) async {
      final events = StubEvents();
      await _pump(
        tester,
        const EventAttendeesScreen(id: 'e1'),
        StubLive(),
        events,
      );
      expect(find.text('No one has said Going yet'), findsOneWidget);
      events.guestsError = StateError('offline');
      await _pump(
        tester,
        const EventAttendeesScreen(id: 'e1'),
        StubLive(),
        events,
      );
      expect(find.text('Couldn’t load attendees'), findsOneWidget);
    });
  });
}

/// A signed-in account from `/me`, in Ghana unless [country] says otherwise.
SignedInViewer _viewer({
  required bool designer,
  bool adult = true,
  bool staff = false,
  String country = 'GH',
}) => SignedInViewer(
  id: 'acct-kofi',
  username: 'kofi.mensah',
  displayName: 'Kofi Mensah',
  isDesigner: designer,
  isAdult: adult,
  isStaff: staff,
  country: country,
);
