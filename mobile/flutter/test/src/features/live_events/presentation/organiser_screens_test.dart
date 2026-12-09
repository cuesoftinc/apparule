import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invite_inbox_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invites_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_tickets_screen.dart';
import 'package:apparule/src/features/live_events/presentation/ticket_tiers_screen.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_app.dart';
import '../../../adaptive/live_lock.dart' show expectButtonsAtDesignedSize;
import 'live_stubs.dart';

const SignedInViewer _designer = SignedInViewer(
  id: 'acc-maison',
  username: 'maisonadaora',
  displayName: 'Maison Adaora',
  isDesigner: true,
  isAdult: true,
);

const SignedInViewer _shopper = SignedInViewer(
  id: 'acc-temi',
  username: 'temi.adeyemi',
  displayName: 'Temi',
  isAdult: true,
);

/// A fake whose viewer hosts the sample events and holds the seeded invite.
EventRepositoryFake _hostFake() => EventRepositoryFake(viewer: 'maisonadaora');

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  StubEvents events, {
  SignedInViewer viewer = _designer,
  Set<String> roles = const <String>{},
  Size size = const Size(393, 1600),
  DateTime? now,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    liveRepository: StubLive(),
    eventRepository: events,
    rolesRepository: RolesRepositoryFake(roles: roles),
    signedInViewer: viewer,
    overrides: <Override>[
      if (now != null)
        clockProvider.overrideWith(
          (ref) =>
              () => now,
        ),
    ],
  );
  await tester.pumpAndSettle();
}

Event _host(String id, EventStatus status, {DateTime? startsAt}) => event(
  id,
  status: status,
  isHost: true,
  startsAt: startsAt,
);

void main() {
  group('My Events', () {
    testWidgets('lists published by default, then drafts and past', (
      tester,
    ) async {
      final events = StubEvents()
        ..mine = <Event>[
          _host('up', EventStatus.upcoming),
          _host('dr', EventStatus.draft),
          _host('old', EventStatus.ended),
          _host('no', EventStatus.cancelled),
        ];
      await _pump(tester, const MyEventsScreen(), events);
      expect(find.text('My Events'), findsOneWidget);
      expect(find.text('New Event'), findsOneWidget);
      expect(find.text('Night Market up'), findsOneWidget);
      expect(find.text('Night Market dr'), findsNothing);

      await tester.tap(find.text('Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('Night Market dr'), findsOneWidget);
      expect(find.text('Draft'), findsWidgets);

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();
      expect(find.text('Night Market old'), findsOneWidget);
      expect(find.text('Night Market no'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
    });

    testWidgets('an empty tab says what goes there and offers New Event', (
      tester,
    ) async {
      await _pump(tester, const MyEventsScreen(), StubEvents());
      await tester.tap(find.text('Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('No drafts'), findsOneWidget);
      expect(find.text('New Event'), findsWidgets);
    });

    testWidgets('an organiser account may open it, a shopper may not', (
      tester,
    ) async {
      final events = StubEvents()
        ..mine = <Event>[_host('up', EventStatus.upcoming)];
      await _pump(
        tester,
        const MyEventsScreen(),
        events,
        viewer: _shopper,
        roles: const <String>{organiserRole},
      );
      expect(find.text('Night Market up'), findsOneWidget);

      await _pump(tester, const MyEventsScreen(), events, viewer: _shopper);
      expect(
        find.text('Events are for organisers and designers'),
        findsOneWidget,
      );
      expect(find.text('Night Market up'), findsNothing);
    });

    testWidgets('a failed read says so and retries', (tester) async {
      final events = StubEvents()..mineError = StateError('offline');
      await _pump(tester, const MyEventsScreen(), events);
      expect(find.text('Try Again'), findsOneWidget);
      events
        ..mineError = null
        ..mine = <Event>[_host('up', EventStatus.upcoming)];
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Night Market up'), findsOneWidget);
    });
  });

  group('Event page host tools', () {
    testWidgets('a draft shows its banner, Publish and its tools', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[_host('dr', EventStatus.draft)];
      await _pump(tester, const EventScreen(id: 'dr'), events);
      expect(find.text('This event is a draft'), findsOneWidget);
      expect(find.text('Edit Event'), findsOneWidget);
      expect(find.text('Tickets'), findsOneWidget);
      expect(find.text('Invite Designers'), findsOneWidget);
      expect(find.text('Delete Draft'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Publish Event'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('publish dr'));
    });

    testWidgets('a published event is cancelled after a confirm', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[_host('up', EventStatus.upcoming)];
      await _pump(tester, const EventScreen(id: 'up'), events);
      expect(find.text('Add to Calendar'), findsOneWidget);
      expect(find.text('Attendees'), findsNothing);
      await tester.tap(find.widgetWithText(Button, 'Cancel Event'));
      await tester.pumpAndSettle();
      expect(events.calls.where((c) => c.startsWith('cancel')), isEmpty);
      await tester.tap(find.widgetWithText(Button, 'Cancel Event').last);
      await tester.pumpAndSettle();
      expect(events.calls, contains('cancel up'));
    });

    testWidgets('a guest sees no host tools', (tester) async {
      final events = StubEvents()..list = <Event>[event('g')];
      await _pump(tester, const EventScreen(id: 'g'), events, viewer: _shopper);
      expect(find.text('Edit Event'), findsNothing);
      expect(find.text('Cancel Event'), findsNothing);
      expect(find.text('Get Tickets'), findsNothing);
    });
  });

  group('Event page for guests', () {
    testWidgets('tickets show the price and open the buyer sheet', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[
          event('evt-bridal-runway').copyWith(
            ticketing: const EventTicketing(fromMinor: 2500, currency: 'GBP'),
          ),
        ];
      await _pump(
        tester,
        const EventScreen(id: 'evt-bridal-runway'),
        events,
        viewer: _shopper,
      );
      expect(find.text('From £25'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Get Tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Test mode'), findsOneWidget);
      expect(find.textContaining('No real money is taken'), findsOneWidget);
      expect(find.text('General'), findsOneWidget);
      expect(find.text('Front Row'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('a sold out event offers no purchase', (tester) async {
      final events = StubEvents()
        ..list = <Event>[
          event('s').copyWith(
            ticketing: const EventTicketing(
              fromMinor: 2500,
              currency: 'GBP',
              soldOut: true,
            ),
          ),
        ];
      await _pump(tester, const EventScreen(id: 's'), events, viewer: _shopper);
      expect(find.text('Sold Out'), findsOneWidget);
      expect(
        tester
            .widget<Button>(find.widgetWithText(Button, 'Sold Out'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('an invited designer answers and the line-up is listed', (
      tester,
    ) async {
      final events = StubEvents(inner: _hostFake())
        ..list = <Event>[
          event('evt-afw-showcase').copyWith(
            myInvite: const EventInviteRef(
              id: 'inv-seed-1',
              state: InviteState.pending,
            ),
            lineup: const <EventPerson>[
              EventPerson(
                id: 'acc-iyabo',
                username: 'iyabo',
                displayName: 'Iyabo Studio',
                isDesigner: true,
              ),
            ],
          ),
        ];
      await _pump(tester, const EventScreen(id: 'evt-afw-showcase'), events);
      expect(find.text('You are invited to this line-up'), findsOneWidget);
      expect(find.text('Line-up'), findsOneWidget);
      expect(find.text('Iyabo Studio'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Accept'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('accept inv-seed-1'));
    });
  });

  group('Ticket checkout', () {
    Future<StubEvents> openSheet(
      WidgetTester tester, {
      String id = 'evt-bridal-runway',
    }) async {
      final events = StubEvents()
        ..list = <Event>[
          event(id).copyWith(
            ticketing: const EventTicketing(fromMinor: 0, currency: 'GBP'),
          ),
        ];
      await _pump(tester, EventScreen(id: id), events, viewer: _shopper);
      await tester.tap(find.widgetWithText(Button, 'Get Tickets'));
      await tester.pumpAndSettle();
      return events;
    }

    testWidgets('a priced tier shows the total, pays and shows the codes', (
      tester,
    ) async {
      final events = await openSheet(tester);
      expect(find.text('Pay £25'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('More tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Pay £50'), findsOneWidget);
      await tester.tap(find.text('Front Row'));
      await tester.pumpAndSettle();
      expect(find.text('Pay £120'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Pay £120'));
      await tester.pumpAndSettle();
      expect(events.calls, contains(startsWith('checkout tier-bridal-vip 2')));
      expect(find.text('Tickets confirmed'), findsOneWidget);
      expect(find.textContaining('Code APP-'), findsNWidgets(2));
      expect(find.text('View My Tickets'), findsOneWidget);
    });

    testWidgets('a free tier is confirmed at once with no payment line', (
      tester,
    ) async {
      final events = await openSheet(tester, id: 'evt-afw-showcase');
      expect(find.text('Get Free Tickets'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Get Free Tickets'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('checkout tier-afw-free 1'));
      expect(events.calls.where((c) => c.startsWith('verify')), isEmpty);
      expect(find.text('Tickets confirmed'), findsOneWidget);
      expect(find.textContaining('Code APP-'), findsOneWidget);
    });
  });

  group('Ticket tiers', () {
    testWidgets('the host sees tiers and sales and adds a tier', (
      tester,
    ) async {
      final events = StubEvents(inner: _hostFake());
      await _pump(
        tester,
        const TicketTiersScreen(eventId: 'evt-bridal-runway'),
        events,
      );
      expect(find.text('Ticket Tiers'), findsOneWidget);
      expect(find.text('Test mode'), findsOneWidget);
      expect(find.text('0 sold · £0 taken'), findsOneWidget);
      expect(find.text('General'), findsOneWidget);
      expect(find.textContaining('0 of 100 sold'), findsOneWidget);

      await tester.tap(find.widgetWithText(Button, 'Add Tier'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).at(0), 'Standing');
      await tester.enterText(find.byType(EditableText).at(1), '10');
      await tester.enterText(find.byType(EditableText).at(2), '40');
      await tester.tap(find.widgetWithText(Button, 'Save Tier'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('createTier Standing'));
      expect(find.text('Standing'), findsOneWidget);
    });

    testWidgets('a tier that has sold opens read only', (tester) async {
      final fake = _hostFake();
      final order = await fake.checkout(
        'evt-bridal-runway',
        tierId: 'tier-bridal-general',
        quantity: 1,
      );
      await fake.verifyPayment(order.order.id);
      final events = StubEvents(inner: fake);
      await _pump(
        tester,
        const TicketTiersScreen(eventId: 'evt-bridal-runway'),
        events,
      );
      expect(find.text('1 sold · £25 taken'), findsOneWidget);
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(
        find.text('This tier has sold, so it cannot be changed or deleted.'),
        findsOneWidget,
      );
      expect(find.text('Save Tier'), findsNothing);
      expect(find.text('Delete Tier'), findsNothing);
    });

    testWidgets('a tier with no name or tickets is not saved', (tester) async {
      final events = StubEvents(inner: _hostFake());
      await _pump(
        tester,
        const TicketTiersScreen(eventId: 'evt-bridal-runway'),
        events,
      );
      await tester.tap(find.widgetWithText(Button, 'Add Tier'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Save Tier'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Add a name and how many tickets'),
        findsOneWidget,
      );
      expect(events.calls.where((c) => c.startsWith('createTier')), isEmpty);
    });
  });

  group('My Tickets', () {
    testWidgets('lists each ticket with its code, and an empty state', (
      tester,
    ) async {
      final fake = EventRepositoryFake();
      final order = await fake.checkout(
        'evt-afw-showcase',
        tierId: 'tier-afw-free',
        quantity: 2,
      );
      expect(order.settled, isTrue);
      await _pump(
        tester,
        const MyTicketsScreen(),
        StubEvents(inner: fake),
        viewer: _shopper,
      );
      expect(find.text('My Tickets'), findsOneWidget);
      expect(find.byType(EventCard), findsNWidgets(2));
      expect(find.textContaining('Code APP-'), findsNWidgets(2));

      await _pump(
        tester,
        const MyTicketsScreen(),
        StubEvents(),
        viewer: _shopper,
      );
      expect(find.text('No tickets yet'), findsOneWidget);
    });
  });

  group('Invites', () {
    testWidgets('the host searches a designer, sends and sees the invite', (
      tester,
    ) async {
      final events = StubEvents(inner: _hostFake());
      await _pump(
        tester,
        const EventInvitesScreen(eventId: 'evt-bridal-runway'),
        events,
      );
      expect(find.text('Invite Designers'), findsOneWidget);
      expect(find.text('Invites'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'aisha');
      await tester.pumpAndSettle();
      expect(find.text('Aisha Garba Atelier'), findsWidgets);
      await tester.tap(find.text('Aisha Garba Atelier').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Open the show');
      await tester.tap(find.widgetWithText(Button, 'Send Invite'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('invite aisha.garba.atelier'));
      expect(find.text('Pending'), findsOneWidget);

      await tester.tap(find.widgetWithText(Button, 'Withdraw'));
      await tester.pumpAndSettle();
      expect(events.calls, contains(startsWith('withdraw')));
      expect(find.text('Withdrawn'), findsOneWidget);
    });

    testWidgets('the invitee reads the inbox and accepts', (tester) async {
      final events = StubEvents(inner: _hostFake());
      await _pump(tester, const EventInviteInboxScreen(), events);
      expect(find.text('Event Invites'), findsOneWidget);
      expect(
        find.text('Your looks would open the show beautifully.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(Button, 'Accept'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('accept inv-seed-1'));
      expect(find.widgetWithText(Button, 'Accept'), findsNothing);
    });

    testWidgets('an empty inbox says so', (tester) async {
      await _pump(
        tester,
        const EventInviteInboxScreen(),
        StubEvents(),
        viewer: _shopper,
      );
      expect(find.text('No invites'), findsOneWidget);
    });
  });

  group('Event form', () {
    final now = DateTime(2999, 1, 1, 8);

    testWidgets('Save Draft sends the event unpublished', (tester) async {
      final events = StubEvents()..list = <Event>[event('made')];
      await _pump(tester, const EventCreateScreen(), events, now: now);
      expect(find.text('Save Draft'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).at(0), 'Ankara Night');
      await tester.enterText(find.byType(EditableText).at(1), 'Hall, Lagos');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Draft'));
      await tester.pumpAndSettle();
      expect(events.created?['publish'], isFalse);
      expect(events.created?['title'], 'Ankara Night');
    });

    testWidgets('an event to edit fills the form and saves its changes', (
      tester,
    ) async {
      final events = StubEvents()
        ..list = <Event>[_host('up', EventStatus.upcoming)];
      await _pump(
        tester,
        const EventCreateScreen(editId: 'up'),
        events,
        now: now,
      );
      expect(find.text('Edit Event'), findsOneWidget);
      expect(find.text('Save Draft'), findsNothing);
      expect(find.text('Night Market up'), findsOneWidget);
      expect(find.text('Landmark Centre, Lagos'), findsOneWidget);
      await tester.enterText(
        find.byType(EditableText).at(0),
        'Night Market Two',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('update up Night Market Two'));
      expect(events.created?['venue'], 'Landmark Centre');
    });
  });

  group('Tablet', () {
    const sizes = <Size>[Size(744, 1133), Size(1024, 1366)];

    for (final size in sizes) {
      testWidgets('the event page carries tickets, line-up and host tools at '
          '${size.width.toInt()}', (tester) async {
        final guest = event('g').copyWith(
          ticketing: const EventTicketing(fromMinor: 2500, currency: 'GBP'),
          lineup: const <EventPerson>[
            EventPerson(
              id: 'acc-iyabo',
              username: 'iyabo',
              displayName: 'Iyabo Studio',
              isDesigner: true,
            ),
          ],
        );
        final events = StubEvents()
          ..list = <Event>[guest, _host('h', EventStatus.upcoming)];
        await _pump(
          tester,
          const EventScreen(id: 'g'),
          events,
          viewer: _shopper,
          size: size,
        );
        expect(find.text('From £25'), findsOneWidget);
        expect(find.text('Iyabo Studio'), findsOneWidget);
        expectButtonsAtDesignedSize(tester, reason: 'guest page');

        await _pump(
          tester,
          const EventScreen(id: 'h'),
          events,
          size: size,
        );
        expect(find.text('Edit Event'), findsOneWidget);
        expect(find.text('Invite Designers'), findsOneWidget);
        expectButtonsAtDesignedSize(tester, reason: 'host page');
      });

      testWidgets('My Events, Tickets and the tier editor draw at '
          '${size.width.toInt()}', (tester) async {
        final events = StubEvents(inner: _hostFake())
          ..mine = <Event>[_host('up', EventStatus.upcoming)];
        await _pump(tester, const MyEventsScreen(), events, size: size);
        expect(find.text('Night Market up'), findsOneWidget);
        await _pump(
          tester,
          const TicketTiersScreen(eventId: 'evt-bridal-runway'),
          events,
          size: size,
        );
        expect(find.text('Ticket Tiers'), findsOneWidget);
        expectButtonsAtDesignedSize(tester, reason: 'tiers page');
        await _pump(tester, const MyTicketsScreen(), events, size: size);
        expect(find.text('My Tickets'), findsOneWidget);
      });
    }
  });

  group('Loading layouts match the loaded rows', () {
    const sizes = <Size>[Size(393, 2400), Size(744, 2400), Size(1024, 2400)];

    for (final size in sizes) {
      testWidgets(
        'My Events, My Tickets and Invites at ${size.width.toInt()}',
        (
          tester,
        ) async {
          for (final screen in <Widget>[
            const MyEventsScreen(),
            const MyTicketsScreen(),
            const EventInviteInboxScreen(),
          ]) {
            final gate = Completer<void>();
            final events = _Gated(gate, inner: _hostFake())
              ..mine = <Event>[
                for (var i = 0; i < 8; i++)
                  _host(
                    'e$i',
                    EventStatus.upcoming,
                    startsAt: day.add(Duration(days: i)),
                  ),
              ];
            final order = await events.inner.checkout(
              'evt-afw-showcase',
              tierId: 'tier-afw-free',
              quantity: 5,
            );
            expect(order.settled, isTrue);
            tester.view
              ..physicalSize = size
              ..devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(const SizedBox());
            await tester.pumpApp(
              screen,
              reducedMotion: true,
              liveRepository: StubLive(),
              eventRepository: events,
              rolesRepository: RolesRepositoryFake(),
              signedInViewer: _designer,
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            List<Rect> rows(Finder f) => <Rect>[
              for (var i = 0; i < f.evaluate().length; i++)
                tester.getRect(f.at(i)),
            ];
            final skeleton = rows(find.byType(EventRowSkeleton));
            expect(skeleton, isNotEmpty);
            gate.complete();
            await tester.pumpAndSettle();
            final loaded = rows(
              find.byWidgetPredicate(
                (w) => w is EventCard && w.layout == EventCardLayout.row,
              ),
            );
            expect(loaded, isNotEmpty);
            int columns(List<Rect> r) =>
                r.where((x) => (x.top - r.first.top).abs() < 1).length;
            expect(
              // A page with fewer rows than columns fills only some of them.
              math.min(columns(skeleton), loaded.length),
              columns(loaded),
              reason: '$screen columns',
            );
            expect(skeleton.first.left, closeTo(loaded.first.left, 1));
            expect(skeleton.first.width, closeTo(loaded.first.width, 1));
            expect(skeleton.first.top, closeTo(loaded.first.top, 1));
          }
        },
      );
    }
  });
}

/// Holds the host's lists until [gate] opens.
class _Gated extends StubEvents {
  _Gated(this.gate, {super.inner});

  final Completer<void> gate;

  @override
  Future<List<Event>> myEvents() async {
    await gate.future;
    return super.myEvents();
  }

  @override
  Future<List<MyTicket>> myTickets() async {
    await gate.future;
    return super.myTickets();
  }

  @override
  Future<List<EventInvite>> myInvites({InviteState? state}) async {
    await gate.future;
    return super.myInvites(state: state);
  }
}
