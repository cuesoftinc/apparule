import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_access_panel.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/pump_app.dart';
import '../live_events/presentation/live_stubs.dart';

PressRepository _repo(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(PressAccessPanel)),
).read(pressRepositoryProvider);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _panel(
  WidgetTester tester, {
  ViewerPersona persona = ViewerPersona.press,
  VoidCallback? onJoin,
  List<Override> overrides = const <Override>[],
}) async {
  _phone(tester);
  await tester.pumpApp(
    Scaffold(
      body: PressAccessPanel(streamId: 'live-1', onJoin: onJoin ?? () {}),
    ),
    viewerPersona: persona,
    overrides: overrides,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a verified journalist asks for access with a note', (
    tester,
  ) async {
    await _panel(tester);
    expect(find.text('Request Press Access'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Request Press Access'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Covering the show');
    await tester.tap(find.widgetWithText(Button, 'Send Request'));
    await tester.pumpAndSettle();

    final passes = (await _repo(tester).myAccreditationsPage()).items;
    expect(passes.single.eventId, 'event-live-1');
    expect(passes.single.note, 'Covering the show');
    expect(find.text('Press Access Requested'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Request Press Access'), findsNothing);
  });

  testWidgets('an approved pass shows its code and lets the journalist in', (
    tester,
  ) async {
    var joined = 0;
    await _panel(tester, onJoin: () => joined++);
    final repo = _repo(tester);
    final pass = await repo.requestAccreditation('event-live-1');
    await repo.decideAccreditation(pass.id, approve: true);
    ProviderScope.containerOf(
      tester.element(find.byType(PressAccessPanel)),
    ).invalidate(pressAccessProvider);
    await tester.pumpAndSettle();

    expect(find.text('Press Access Approved'), findsOneWidget);
    expect(find.text('Pass PRESS-ABCD-2345'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Join Stream'));
    expect(joined, 1);
  });

  testWidgets('a decline shows the host note and allows another request', (
    tester,
  ) async {
    await _panel(tester);
    final repo = _repo(tester);
    final pass = await repo.requestAccreditation('event-live-1');
    await repo.decideAccreditation(pass.id, approve: false);
    ProviderScope.containerOf(
      tester.element(find.byType(PressAccessPanel)),
    ).invalidate(pressAccessProvider);
    await tester.pumpAndSettle();

    expect(
      find.text('The host declined your request: We have no press seats left'),
      findsOneWidget,
    );
    expect(find.widgetWithText(Button, 'Request Press Access'), findsOneWidget);
  });

  testWidgets('an unverified press account is told staff must verify first', (
    tester,
  ) async {
    await _panel(tester);
    // A new outlet drops the badge.
    await _repo(tester).saveProfile(const PressProfile(outlet: 'New Outlet'));
    ProviderScope.containerOf(
      tester.element(find.byType(PressAccessPanel)),
    ).invalidate(pressAccessProvider);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Staff must verify your press account before you can ask for access.',
      ),
      findsOneWidget,
    );
    expect(find.text('Open Press Settings'), findsOneWidget);
    expect(find.text('Request Press Access'), findsNothing);
  });

  testWidgets('an account without the press role sees nothing', (tester) async {
    await _panel(tester, persona: ViewerPersona.shopper);
    expect(find.text('Request Press Access'), findsNothing);
    expect(find.byType(Button), findsNothing);
  });

  testWidgets('a deployment without press accounts shows nothing', (
    tester,
  ) async {
    await _panel(
      tester,
      overrides: <Override>[
        capabilitiesAre(const Capabilities(pressBuyers: false)),
      ],
    );
    expect(find.text('Request Press Access'), findsNothing);
  });

  testWidgets('the ticket wall of a live show carries the request', (
    tester,
  ) async {
    _phone(tester);
    final live = StubLive()
      ..streams = <LiveStream>[aStream('live-1')]
      ..oneError = LiveTicketRequired(
        'This show needs a ticket',
        eventId: 'e9',
        title: 'Opening Night',
      );
    await tester.pumpApp(
      const LiveViewerScreen(id: 'live-1'),
      liveRepository: live,
      viewerPersona: ViewerPersona.press,
    );
    await tester.pumpAndSettle();
    expect(find.text('Get Ticket'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Request Press Access'), findsOneWidget);
  });
}
