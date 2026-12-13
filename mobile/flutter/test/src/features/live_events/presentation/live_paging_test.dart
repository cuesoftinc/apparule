import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invite_inbox_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invites_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_tickets_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/paged_list_checks.dart';
import '../../../../helpers/pump_app.dart';
import 'live_stubs.dart';

const SignedInViewer _designer = SignedInViewer(
  id: 'acc-maison',
  username: 'maisonadaora',
  displayName: 'Maison Adaora',
  isDesigner: true,
  isAdult: true,
);

/// 45 sources in pages of 20, every page read recorded in [probe].
class _Events extends StubEvents {
  _Events(this.probe, {this.invites = const <EventInvite>[]});

  final PageProbe probe;
  final List<EventInvite> invites;
  final List<MyTicket> tickets = <MyTicket>[];

  @override
  Future<PagedPage<Event>> eventsPage({
    String? fashionWeekId,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(await events(fashionWeekId: fashionWeekId), cursor);
  }

  @override
  Future<PagedPage<Event>> myEventsPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(await myEvents(), cursor);
  }

  @override
  Future<PagedPage<FashionWeek>> fashionWeeksPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(await fashionWeeks(), cursor);
  }

  @override
  Future<PagedPage<EventAttendee>> guestsPage(
    String id, {
    required bool going,
    String? cursor,
  }) async {
    if (going) probe.read(cursor);
    return pageOfList(going ? this.going : interested, cursor);
  }

  @override
  Future<PagedPage<MyTicket>> myTicketsPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(tickets, cursor);
  }

  @override
  Future<PagedPage<EventInvite>> myInvitesPage({
    InviteState? state,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(invites, cursor);
  }

  @override
  Future<PagedPage<EventInvite>> eventInvitesPage(
    String eventId, {
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(invites, cursor);
  }
}

class _Live extends StubLive {
  _Live(this.probe);

  final PageProbe probe;

  @override
  Future<PagedPage<LiveStream>> livePage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(streams, cursor);
  }
}

Future<PageProbe> _open(
  WidgetTester tester,
  Widget screen, {
  required _Events Function(PageProbe probe) events,
  StubLive Function(PageProbe probe)? live,
  double height = 600,
}) async {
  final probe = PageProbe();
  tester.view
    ..physicalSize = Size(393, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    liveRepository: live?.call(probe) ?? StubLive(),
    eventRepository: events(probe),
    signedInViewer: _designer,
    overrides: <Override>[capabilitiesAre(Capabilities.all)],
  );
  await tester.pumpAndSettle();
  return probe;
}

List<Event> _events(int n, {bool host = false, String? week}) => <Event>[
  for (var i = 0; i < n; i++) event('e$i', isHost: host, fashionWeekId: week),
];

void main() {
  pagedListTests(
    'Events',
    open: (tester) => _open(
      tester,
      const EventsScreen(),
      events: (probe) => _Events(probe)..list = _events(45),
    ),
    row: (i) => 'Night Market e$i',
  );

  pagedListTests(
    'My Events',
    open: (tester) => _open(
      tester,
      const MyEventsScreen(),
      events: (probe) => _Events(probe)..mine = _events(45, host: true),
    ),
    row: (i) => 'Night Market e$i',
  );

  pagedListTests(
    'Fashion Weeks',
    open: (tester) => _open(
      tester,
      const FashionWeeksScreen(),
      events: (probe) =>
          _Events(probe)
            ..weeks = <FashionWeek>[for (var i = 0; i < 45; i++) week('w$i')],
    ),
    row: (i) => 'Africa Fashion Week w$i',
  );

  pagedListTests(
    'Fashion Week events',
    open: (tester) => _open(
      tester,
      const FashionWeekScreen(id: 'w1'),
      height: 900,
      events: (probe) => _Events(probe)
        ..weeks = <FashionWeek>[week('w1')]
        ..list = _events(45, week: 'w1'),
    ),
    row: (i) => 'Night Market e$i',
  );

  pagedListTests(
    'Event attendees',
    open: (tester) => _open(
      tester,
      const EventAttendeesScreen(id: 'e1'),
      events: (probe) => _Events(probe)
        ..going = <EventAttendee>[for (var i = 0; i < 45; i++) guest('g$i')],
    ),
    row: (i) => 'Name g$i',
  );

  pagedListTests(
    'My tickets',
    open: (tester) => _open(
      tester,
      const MyTicketsScreen(),
      events: (probe) {
        final events = _Events(probe);
        for (var i = 0; i < 45; i++) {
          events.tickets.add(
            MyTicket(
              ticket: Ticket(id: 't$i', code: 'APP-$i'),
              order: const TicketOrder(
                id: 'o',
                status: TicketOrderStatus.paid,
                quantity: 1,
                amountMinor: 0,
                currency: 'GBP',
              ),
              event: EventSummary(id: 'e$i', title: 'Show $i', startsAt: day),
            ),
          );
        }
        return events;
      },
    ),
    row: (i) => 'Show $i',
  );

  List<EventInvite> invites(int n, {required bool inbox}) => <EventInvite>[
    for (var i = 0; i < n; i++)
      EventInvite(
        id: 'i$i',
        state: InviteState.accepted,
        invitee: inbox
            ? null
            : EventPerson(
                id: 'acc-d$i',
                username: 'd$i',
                displayName: 'Designer $i',
              ),
        event: inbox
            ? EventSummary(id: 'e$i', title: 'Invite $i', startsAt: day)
            : null,
      ),
  ];

  pagedListTests(
    'Event invites inbox',
    open: (tester) => _open(
      tester,
      const EventInviteInboxScreen(),
      events: (probe) => _Events(probe, invites: invites(45, inbox: true)),
    ),
    row: (i) => 'Invite $i',
  );

  pagedListTests(
    'Host invites',
    open: (tester) => _open(
      tester,
      const EventInvitesScreen(eventId: 'e1'),
      events: (probe) => _Events(probe, invites: invites(45, inbox: false)),
    ),
    row: (i) => 'Designer $i',
  );

  pagedListTests(
    'Runways replays',
    open: (tester) => _open(
      tester,
      const RunwaysScreen(),
      events: (_) => _Events(PageProbe()),
      live: (probe) => _Live(probe)
        ..streams = <LiveStream>[
          for (var i = 0; i < 45; i++)
            aStream('s$i', state: LiveState.replay, title: 'Replay $i'),
        ],
    ),
    row: (i) => 'Replay $i',
  );
}
