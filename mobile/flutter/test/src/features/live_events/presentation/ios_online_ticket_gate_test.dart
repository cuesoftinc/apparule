import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import 'live_stubs.dart';

// Apple guideline 3.1.1: a paid ticket to an online event, or to any event
// whose live stream is for ticket holders only, opens an in-app live stream,
// so the iOS app sells none. Free tickets, in-person events with no
// ticket-only stream (3.1.3(e)), Android and the web are unchanged.

final TargetPlatformVariant _ios = TargetPlatformVariant.only(
  TargetPlatform.iOS,
);
final TargetPlatformVariant _android = TargetPlatformVariant.only(
  TargetPlatform.android,
);

const String _notSold = 'Tickets for this event aren’t sold in the iOS app.';

const SignedInViewer _shopper = SignedInViewer(
  id: 'acc-temi',
  username: 'temi.adeyemi',
  displayName: 'Temi',
  isAdult: true,
);

const EventTicketing _paid = EventTicketing(fromMinor: 2500, currency: 'GBP');

/// An event with a free tier and a paid one.
class _MixedTiers extends StubEvents {
  @override
  Future<List<TicketTier>> ticketTiers(String eventId) async => <TicketTier>[
    TicketTier(
      id: 'tier-free',
      eventId: eventId,
      name: 'Free Stream',
      priceMinor: 0,
      currency: 'GBP',
      quantity: 100,
    ),
    TicketTier(
      id: 'tier-paid',
      eventId: eventId,
      name: 'Backstage Pass',
      priceMinor: 2500,
      currency: 'GBP',
      quantity: 100,
    ),
  ];
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  StubEvents events, {
  StubLive? live,
}) async {
  tester.view
    ..physicalSize = const Size(393, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    liveRepository: live ?? StubLive(),
    eventRepository: events,
    signedInViewer: _shopper,
  );
  await tester.pumpAndSettle();
}

Future<void> _eventPage(
  WidgetTester tester, {
  required bool online,
  EventTicketing ticketing = _paid,
  StubEvents? events,
  String? liveId,
  LiveAccess? liveAccess,
}) async {
  final stub = (events ?? StubEvents())
    ..list = <Event>[
      event(
        'evt-bridal-runway',
        online: online,
        liveId: liveId,
        liveAccess: liveAccess,
      ).copyWith(ticketing: ticketing),
    ];
  await _pump(tester, const EventScreen(id: 'evt-bridal-runway'), stub);
}

void main() {
  testWidgets(
    'on iOS a paid online event shows its line and no way to buy',
    (tester) async {
      expect(canBuyOnlineEventTickets, isFalse);
      await _eventPage(tester, online: true);
      expect(find.text('Tickets'), findsOneWidget);
      expect(find.text(_notSold), findsOneWidget);
      expect(find.text('From £25'), findsNothing);
      expect(find.widgetWithText(Button, 'Get Tickets'), findsNothing);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS a paid in-person event with no stream still sells tickets',
    (tester) async {
      await _eventPage(tester, online: false);
      expect(find.text(_notSold), findsNothing);
      expect(find.text('From £25'), findsOneWidget);
      await tester.tap(find.widgetWithText(Button, 'Get Tickets'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Button, 'Pay £25'), findsOneWidget);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS a paid in-person event with a ticket-only stream sells none',
    (tester) async {
      await _eventPage(
        tester,
        online: false,
        liveId: 'live-1',
        liveAccess: LiveAccess.ticketed,
      );
      expect(find.text(_notSold), findsOneWidget);
      expect(find.text('From £25'), findsNothing);
      expect(find.widgetWithText(Button, 'Get Tickets'), findsNothing);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS a stream whose access is unread counts as ticket-only',
    (tester) async {
      await _eventPage(tester, online: false, liveId: 'live-1');
      expect(find.text(_notSold), findsOneWidget);
      expect(find.widgetWithText(Button, 'Get Tickets'), findsNothing);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS a paid in-person event with a free stream still sells tickets',
    (tester) async {
      await _eventPage(
        tester,
        online: false,
        liveId: 'live-1',
        liveAccess: LiveAccess.free,
      );
      expect(find.text(_notSold), findsNothing);
      await tester.tap(find.widgetWithText(Button, 'Get Tickets'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Button, 'Pay £25'), findsOneWidget);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS an online event with a free tier offers only the free tier',
    (tester) async {
      await _eventPage(
        tester,
        online: true,
        ticketing: const EventTicketing(fromMinor: 0, currency: 'GBP'),
        events: _MixedTiers(),
      );
      await tester.tap(find.widgetWithText(Button, 'Get Tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Free Stream'), findsOneWidget);
      expect(find.text('Backstage Pass'), findsNothing);
      expect(find.widgetWithText(Button, 'Get Free Tickets'), findsOneWidget);
      expect(find.textContaining('Pay £'), findsNothing);
    },
    variant: _ios,
  );

  testWidgets(
    'on iOS the ticket wall of a paid online show offers no ticket',
    (tester) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1')]
        ..oneError = LiveTicketRequired(
          'This show needs a ticket',
          eventId: 'e9',
          title: 'Opening Night',
        );
      final events = StubEvents()
        ..list = <Event>[event('e9', online: true).copyWith(ticketing: _paid)];
      await _pump(tester, const LiveViewerScreen(id: 's1'), events, live: live);
      expect(find.text('This show needs a ticket'), findsWidgets);
      expect(find.text('Opening Night is open to ticket holders.'), findsOne);
      expect(find.text('Get Ticket'), findsNothing);
    },
    variant: _ios,
  );

  testWidgets(
    'on Android a paid online event still sells tickets',
    (tester) async {
      expect(canBuyOnlineEventTickets, isTrue);
      await _eventPage(tester, online: true);
      expect(find.text(_notSold), findsNothing);
      expect(find.text('From £25'), findsOneWidget);
      expect(find.widgetWithText(Button, 'Get Tickets'), findsOneWidget);
    },
    variant: _android,
  );
}
