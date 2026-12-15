import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service_fake.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_broadcast_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_launch.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_summary_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_video.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/icon_action.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/reduced_motion.dart';
import '../../../../helpers/stub_dio.dart';
import 'live_stubs.dart';

/// An API that answers `GET /me` with [me] and nothing else.
Dio _meServer(Map<String, Object?> me) =>
    Dio()
      ..httpClientAdapter = StubAdapter(
        (options, _) => options.path == '/api/v1/me'
            ? stubJson(200, me)
            : stubJson(404, <String, Object?>{}),
      );

/// What the stub video builder saw.
class _Video {
  String? url;
  VoidCallback? fail;
  VoidCallback? playing;
}

class _Rig {
  _Rig({
    required this.router,
    required this.live,
    required this.events,
    required this.broadcast,
    required this.video,
    required this.container,
  });

  final GoRouter router;
  final StubLive live;
  final StubEvents events;
  final BroadcastServiceFake broadcast;
  final _Video video;
  final ProviderContainer container;
}

/// Taps Go Live, the action that ends the setup page's content.
Future<void> _tapGoLive(WidgetTester tester, {bool warnIfMissed = true}) async {
  final start = find.widgetWithText(Button, 'Go Live');
  await tester.scrollUntilVisible(
    start,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(start, warnIfMissed: warnIfMissed);
  await tester.pumpAndSettle();
}

Future<_Rig> _pump(
  WidgetTester tester,
  Widget screen, {
  StubLive? live,
  StubEvents? events,
  BroadcastServiceFake? broadcast,
  bool designer = true,
  bool settle = true,
  Duration poll = Duration.zero,
  SafetyRepositoryFake? safety,
  Map<String, Object?>? me,
  List<Override> overrides = const <Override>[],
  LiveScaleRepository? scale,
  bool pushed = false,
}) async {
  disableTestAnimations(tester);
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stubLive = live ?? StubLive();
  final stubEvents = events ?? StubEvents();
  final stubBroadcast = broadcast ?? BroadcastServiceFake();
  final video = _Video();
  final router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (context, state) =>
            pushed ? const Scaffold(body: Text('HOME')) : screen,
      ),
      GoRoute(path: '/room', builder: (context, state) => screen),
      GoRoute(
        path: '/live/go/broadcast/:id',
        builder: (context, state) =>
            Text('BROADCAST ${state.pathParameters['id']}'),
      ),
      GoRoute(
        path: '/live/go/summary/:id',
        builder: (context, state) =>
            Text('SUMMARY ${state.pathParameters['id']}'),
      ),
      GoRoute(
        path: '/runways',
        builder: (context, state) => const Text('RUNWAYS'),
      ),
    ],
  );
  final container = ProviderContainer(
    overrides: <Override>[
      ...fakeRepositoryOverrides(
        // A signed-in [me] reads the real viewer from `/me`, not the persona.
        apiAuth: me != null,
        persistenceService: InMemoryPersistenceService(),
        liveRepository: stubLive,
        liveScaleRepository: scale,
        eventRepository: stubEvents,
        broadcastService: stubBroadcast,
        safetyRepository: safety,
        earningsRepository: EarningsRepositoryFake(
          viewer: designer
              ? ViewerPersona.designer.username
              : ViewerPersona.shopper.username,
          resolveDelay: Duration.zero,
        ),
      ),
      liveRoomPollProvider.overrideWithValue(poll),
      if (me != null) apiClientProvider.overrideWithValue(_meServer(me)),
      ...overrides,
      liveVideoBuilderProvider.overrideWithValue((
        context, {
        required url,
        required poster,
        required onError,
        required onPlaying,
      }) {
        video
          ..url = url
          ..fail = onError
          ..playing = onPlaying;
        return const ColoredBox(color: Color(0xFF223344));
      }),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  if (pushed) {
    // The push future resolves only when the route pops.
    unawaited(router.push<void>('/room'));
    await tester.pumpAndSettle();
  }
  return _Rig(
    router: router,
    live: stubLive,
    events: stubEvents,
    broadcast: stubBroadcast,
    video: video,
    container: container,
  );
}

LiveComment _comment(String id, String text, {bool host = false}) =>
    LiveComment(
      id: id,
      author: host ? 'zainab' : 'chidi',
      avatarAsset: '',
      text: text,
      at: day,
      isHost: host,
    );

void main() {
  group('Live Viewer', () {
    testWidgets('a live stream shows the host, the chat, and sends a comment', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream('s1', manifest: 'http://host:8888/live/s1/index.m3u8'),
        ]
        ..comments0 = <LiveComment>[
          _comment('c1', 'That Ankara suit is beautiful'),
          _comment('c2', 'Five days, cut to measure.', host: true),
        ];
      final rig = await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Atelier Zainab'), findsOneWidget);
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
      expect(find.text('1.2k'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('That Ankara suit is beautiful'), findsOneWidget);
      expect(find.text('Host'), findsOneWidget);
      expect(rig.video.url, 'http://host:8888/live/s1/index.m3u8');
      await tester.enterText(find.byType(EditableText), 'Lovely');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(live.calls, contains('comment Lovely'));
      expect(find.text('Lovely'), findsOneWidget);
    });

    testWidgets('a pinned look shows its chip and a quiet chat says so', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream(
            's1',
            commentsEnabled: false,
            lookPostId: 'post-ifeoma-lace-gown',
          ),
        ];
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        scale: LiveScaleRepositoryFake(),
      );
      expect(find.byType(LookTagChip), findsOneWidget);
      expect(find.text('Comments are off'), findsOneWidget);
    });

    testWidgets(
      'a running order replaces the pinned look and marks the one on now',
      (tester) async {
        final live = StubLive()
          ..streams = <LiveStream>[
            aStream('s1', lookPostId: 'post-ifeoma-lace-gown'),
          ];
        await _pump(
          tester,
          const LiveViewerScreen(id: 's1'),
          live: live,
          scale: LiveScaleRepositoryFake(looks: sampleRunwayLooks),
        );
        expect(find.text('On now · Lace Gown · £185'), findsOneWidget);
        expect(find.text('Agbada Suit · £240'), findsOneWidget);
        expect(find.byType(LookTagChip), findsAtLeastNWidgets(2));
      },
    );

    testWidgets(
      'a full room narrows the chat and says so; a closed one stops it',
      (tester) async {
        final live = StubLive()
          ..streams = <LiveStream>[
            aStream(
              's1',
              load: const LiveLoad(
                level: LiveLoadLevel.overflow,
                chat: LiveChatMode.closed,
                pollCommentsMs: 15000,
              ),
            ),
          ];
        await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
        expect(find.byKey(const Key('live-load-notice')), findsOneWidget);
        expect(find.text('Chat is closed in this full room'), findsOneWidget);
      },
    );

    testWidgets(
      'a ticketed show with no ticket says so and points at the event',
      (tester) async {
        final live = StubLive()
          ..streams = <LiveStream>[aStream('s1')]
          ..oneError = LiveTicketRequired(
            'This show needs a ticket',
            eventId: 'e9',
            title: 'Opening Night',
          );
        await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
        expect(find.text('This show needs a ticket'), findsWidgets);
        expect(find.text('Get Ticket'), findsOneWidget);
        expect(
          find.textContaining('Opening Night is a ticketed show'),
          findsOneWidget,
        );
      },
    );

    testWidgets('the ⋯ control reports the live stream', (tester) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        safety: safety,
      );
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      expect(find.text('Report Live Stream'), findsWidgets);
      await tester.tap(find.text('Spam or scam'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Submit Report'));
      await tester.pumpAndSettle();
      expect(safety.filedReports.single.subject.kind, ReportSubjectKind.live);
      expect(safety.filedReports.single.subject.id, 's1');
    });

    testWidgets('a long press reports a viewer comment and offers Block', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1')]
        ..comments0 = <LiveComment>[
          LiveComment(
            id: 'c9',
            author: 'obi.nnamdi',
            avatarAsset: '',
            text: 'DM me for a cheaper copy',
            at: DateTime.utc(2026, 12, 7, 9),
          ),
        ];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        safety: safety,
      );
      await tester.longPress(find.text('DM me for a cheaper copy'));
      await tester.pumpAndSettle();
      expect(find.text('Report Comment'), findsWidgets);
      await tester.tap(find.text('Spam or scam'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Submit Report'));
      await tester.pumpAndSettle();
      final filed = safety.filedReports.single.subject;
      expect(filed.kind, ReportSubjectKind.liveComment);
      expect(filed.id, 'c9');
      await tester.tap(find.text('Block obi.nnamdi'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Block obi.nnamdi'));
      await tester.pumpAndSettle();
      expect(await safety.isBlocked('obi.nnamdi'), isTrue);
      // The commenter's lines leave the chat at once and stay gone through
      // the next read; the toast says so, as after a direct Block.
      expect(find.text('DM me for a cheaper copy'), findsNothing);
      expect(find.text('You blocked @obi.nnamdi'), findsOneWidget);
      expect(
        safety.blockSources.single.from?.kind,
        ReportSubjectKind.liveComment,
      );
    });

    testWidgets('Report then Block on the stream leaves the room, as Block '
        'does', (tester) async {
      final stream = aStream('s1');
      final live = StubLive()..streams = <LiveStream>[stream];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        safety: safety,
        pushed: true,
      );
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam or scam'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Submit Report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block ${stream.hostName}'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Button, 'Block ${stream.hostName}'));
      await tester.pumpAndSettle();
      expect(await safety.isBlocked(stream.host), isTrue);
      expect(find.text('HOME'), findsOneWidget);
      expect(find.text('You blocked @${stream.host}'), findsOneWidget);
    });

    testWidgets('the signed-in account sees no Report on its own line or its '
        'own stream, whatever the sample persona is', (tester) async {
      final stream = aStream('s1');
      final live = StubLive()
        ..streams = <LiveStream>[stream]
        ..comments0 = <LiveComment>[
          LiveComment(
            id: 'c2',
            author: 'ada.real',
            avatarAsset: '',
            text: 'My own line',
            at: DateTime.utc(2026, 12, 7, 9),
          ),
        ];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        safety: safety,
        me: <String, Object?>{
          'id': 'acc-ada',
          'username': 'ada.real',
          'display_name': 'Ada Real',
        },
      );
      // The own line carries no long press at all: no control that does
      // nothing.
      final line = tester.widget<GestureDetector>(
        find.byKey(const ValueKey<String>('c2')),
      );
      expect(line.onLongPress, isNull);
      await tester.longPress(find.text('My own line'));
      await tester.pumpAndSettle();
      expect(find.text('Report Comment'), findsNothing);
      expect(safety.filedReports, isEmpty);
    });

    testWidgets("a long press on the host's own line reports nothing", (
      tester,
    ) async {
      final stream = aStream('s1');
      final live = StubLive()
        ..streams = <LiveStream>[stream]
        ..comments0 = <LiveComment>[
          LiveComment(
            id: 'c1',
            author: stream.host,
            avatarAsset: '',
            text: 'Welcome in',
            at: DateTime.utc(2026, 12, 7, 9),
            isHost: true,
          ),
        ];
      final safety = SafetyRepositoryFake();
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        safety: safety,
      );
      await tester.longPress(find.text('Welcome in'));
      await tester.pumpAndSettle();
      expect(find.text('Report Comment'), findsNothing);
    });

    testWidgets('a host watching their own stream gets no Report control', (
      tester,
    ) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        me: <String, Object?>{
          'id': 'acc-zainab',
          'username': 'zainab',
          'display_name': 'Atelier Zainab',
        },
      );
      expect(find.text('Ankara Fittings Live'), findsOneWidget);
      expect(find.bySemanticsLabel('More'), findsNothing);
    });

    testWidgets('a reaction is sent to the engine', (tester) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
      await tester.tap(find.text('🔥'));
      await tester.pump();
      expect(live.calls, contains('react fire 1'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a stream with no chat yet invites the first hello', (
      tester,
    ) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
      expect(find.text('Be the first to say hi'), findsOneWidget);
    });

    testWidgets('new comments and reactions arrive with the next read', (
      tester,
    ) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        poll: const Duration(seconds: 3),
      );
      live
        ..comments0 = <LiveComment>[_comment('c1', 'Hello from later')]
        ..streams = <LiveStream>[
          aStream('s1', reactions: const <String, int>{'heart': 2}),
        ];
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Hello from later'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('loading says it is connecting', (tester) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        settle: false,
      );
      expect(find.text('Connecting to the live…'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('a player that fails says it is reconnecting', (tester) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream('s1', manifest: 'http://host:8888/live/s1/index.m3u8'),
        ];
      final rig = await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Connecting to the live…'), findsOneWidget);
      rig.video.fail!();
      await tester.pump();
      expect(find.text('Connection lost. Reconnecting…'), findsOneWidget);
    });

    testWidgets('an ended stream says so and goes back to Runways', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1', state: LiveState.ended)];
      await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
      expect(find.text('This live has ended'), findsOneWidget);
      expect(find.text('Replay'), findsOneWidget);
      expect(find.text('Back to Runways'), findsOneWidget);
      expect(find.text('Add a comment'), findsNothing);
    });

    testWidgets('a 410 from the engine is the ended state', (tester) async {
      final live = StubLive()
        ..oneError = ApiFailure('gone', status: 410, code: 'live_ended');
      await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
      expect(find.text('This live has ended'), findsOneWidget);
    });

    testWidgets('a stream that has not started shows when and a reminder', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[
          aStream(
            's1',
            state: LiveState.upcoming,
            eventId: 'e1',
            startsAt: day,
          ),
        ];
      final events = StubEvents()..list = <Event>[event('e1')];
      await _pump(
        tester,
        const LiveViewerScreen(id: 's1'),
        live: live,
        events: events,
      );
      expect(find.text('Atelier Zainab is not live yet'), findsOneWidget);
      await tester.tap(find.text('Remind Me'));
      await tester.pumpAndSettle();
      expect(events.calls, contains('rsvp e1 interested'));
      expect(find.text('We will remind you'), findsOneWidget);
    });

    testWidgets(
      'a failed read offers Try Again; a missing one is not available',
      (tester) async {
        final live = StubLive()..oneError = StateError('offline');
        await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
        expect(find.text('Couldn’t load this live'), findsOneWidget);
        live
          ..oneError = null
          ..streams = <LiveStream>[aStream('s1')];
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(find.text('Atelier Zainab'), findsOneWidget);
      },
    );

    testWidgets('a missing stream is not available', (tester) async {
      final live = StubLive()..oneError = NotFoundError('no');
      await _pump(tester, const LiveViewerScreen(id: 's1'), live: live);
      expect(find.text('This live isn’t available'), findsOneWidget);
    });
  });

  group('Go Live setup', () {
    testWidgets('a shopper cannot go live and is told why', (tester) async {
      await _pump(tester, const GoLiveScreen(), designer: false);
      expect(find.text('Live is for designers'), findsOneWidget);
      expect(find.text('Go Live'), findsOneWidget);
    });

    // The API's whole rule (live.go): a designer aged 18 and over; an account
    // with no band is held to the under-18 rules.
    for (final band in <String?>['13_17', null]) {
      testWidgets('a designer with age band $band is told why before setup', (
        tester,
      ) async {
        final live = StubLive();
        await _pump(
          tester,
          const GoLiveScreen(),
          live: live,
          me: <String, Object?>{
            'id': 'acc-zainab',
            'username': 'zainab',
            'designer': <String, Object?>{'enabled': true},
            'age_band': band,
          },
        );
        expect(find.text('Live is for designers'), findsOneWidget);
        expect(find.byType(EditableText), findsNothing);
        expect(live.calls.where((c) => c.startsWith('goLive')), isEmpty);
      });
    }

    testWidgets('an adult designer from /me reaches the setup', (tester) async {
      await _pump(
        tester,
        const GoLiveScreen(),
        me: <String, Object?>{
          'id': 'acc-zainab',
          'username': 'zainab',
          'designer': <String, Object?>{'enabled': true},
          'age_band': '18_plus',
        },
      );
      expect(find.text('Live is for designers'), findsNothing);
      expect(find.byType(EditableText), findsWidgets);
    });

    // live.go checkLiveHost: staff host without a band, but only as designers.
    for (final band in <String?>['13_17', null]) {
      testWidgets('a staff designer with age band $band reaches the setup', (
        tester,
      ) async {
        await _pump(
          tester,
          const GoLiveScreen(),
          me: <String, Object?>{
            'id': 'acc-zainab',
            'username': 'zainab',
            'designer': <String, Object?>{'enabled': true},
            'age_band': band,
            'is_staff': true,
          },
        );
        expect(find.text('Live is for designers'), findsNothing);
        expect(find.byType(EditableText), findsWidgets);
      });
    }

    testWidgets('a staff account with no designer profile is told why', (
      tester,
    ) async {
      await _pump(
        tester,
        const GoLiveScreen(),
        me: <String, Object?>{
          'id': 'acc-staff',
          'username': 'staff',
          'age_band': '18_plus',
          'is_staff': true,
        },
      );
      expect(find.text('Live is for designers'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('a designer previews, names the live and opens the channel', (
      tester,
    ) async {
      final live = StubLive();
      final rig = await _pump(tester, const GoLiveScreen(), live: live);
      expect(rig.broadcast.calls, contains('prepare'));
      expect(
        find.text(
          'Streams last up to 4 hours and end after 5 minutes with no signal.',
        ),
        findsOneWidget,
      );
      await _tapGoLive(tester);
      expect(find.text('What are you showing?'), findsWidgets);
      expect(live.calls.where((c) => c.startsWith('goLive')), isEmpty);
      await tester.enterText(
        find.byType(EditableText).first,
        'Ankara Fittings Live',
      );
      await _tapGoLive(tester);
      expect(
        live.calls,
        containsAllInOrder(<String>[
          'goLive Ankara Fittings Live',
          'ingest new',
        ]),
      );
      expect(find.text('BROADCAST new'), findsOneWidget);
      expect(
        rig.container.read(broadcastLaunchProvider).ingest?.publishUrl,
        'rtmp://host:1935/live/abc?key=k',
      );
    });

    testWidgets(
      'a host picks a ticketed show, sees its tiers, and goes live ticketed',
      (tester) async {
        final live = StubLive();
        final scale = LiveScaleRepositoryFake();
        final hosted = event('e1', isHost: true);
        await _pump(
          tester,
          const GoLiveScreen(),
          live: live,
          scale: scale,
          overrides: <Override>[
            hostedEventsProvider.overrideWith((ref) async => <Event>[hosted]),
            ticketTiersProvider('e1').overrideWith(
              (ref) async => const <TicketTier>[
                TicketTier(
                  id: 't1',
                  eventId: 'e1',
                  name: 'General',
                  priceMinor: 500000,
                  currency: 'NGN',
                  quantity: 100,
                  sold: 10,
                ),
              ],
            ),
          ],
        );
        expect(find.text('Free'), findsWidgets);
        await tester.tap(find.widgetWithText(AppSelectField, 'Who Can Watch'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ticketed · Night Market e1'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('go-live-tiers')), findsOneWidget);
        expect(find.textContaining('General'), findsOneWidget);
        expect(iconAction('Edit Ticket Tiers'), findsOneWidget);
        await tester.enterText(
          find.byType(EditableText).first,
          'Opening Night',
        );
        await _tapGoLive(tester);
        expect(live.lastEventId, 'e1');
        expect(scale.access, LiveAccess.ticketed);
        expect(find.text('BROADCAST new'), findsOneWidget);
      },
    );

    testWidgets(
      'a ticketed show with no tier waits and asks the server nothing',
      (tester) async {
        final live = StubLive();
        final hosted = event('e1', isHost: true);
        await _pump(
          tester,
          const GoLiveScreen(),
          live: live,
          overrides: <Override>[
            hostedEventsProvider.overrideWith((ref) async => <Event>[hosted]),
            ticketTiersProvider(
              'e1',
            ).overrideWith((ref) async => <TicketTier>[]),
          ],
        );
        await tester.tap(find.widgetWithText(AppSelectField, 'Who Can Watch'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ticketed · Night Market e1'));
        await tester.pumpAndSettle();
        expect(iconAction('Add Ticket Tiers'), findsOneWidget);
        expect(find.text('Add ticket tiers first'), findsOneWidget);
        await tester.enterText(
          find.byType(EditableText).first,
          'Opening Night',
        );
        await _tapGoLive(tester, warnIfMissed: false);
        expect(live.calls.where((c) => c.startsWith('goLive')), isEmpty);
      },
    );

    testWidgets('a show the server still refuses is closed and says why', (
      tester,
    ) async {
      final live = StubLive();
      final hosted = event('e1', isHost: true);
      await _pump(
        tester,
        const GoLiveScreen(),
        live: live,
        scale: _RefusingScale(),
        overrides: <Override>[
          hostedEventsProvider.overrideWith((ref) async => <Event>[hosted]),
          ticketTiersProvider('e1').overrideWith(
            (ref) async => const <TicketTier>[
              TicketTier(
                id: 't1',
                eventId: 'e1',
                name: 'General',
                priceMinor: 500000,
                currency: 'NGN',
                quantity: 100,
              ),
            ],
          ),
        ],
      );
      await tester.tap(find.widgetWithText(AppSelectField, 'Who Can Watch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ticketed · Night Market e1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, 'Opening Night');
      await _tapGoLive(tester);
      expect(live.calls, contains('end new'));
      expect(live.calls.where((c) => c.startsWith('ingest')), isEmpty);
      expect(
        find.text('Add a ticket tier to the event before going live ticketed.'),
        findsOneWidget,
      );
    });

    testWidgets('a pinned look and the chat switch go to the engine', (
      tester,
    ) async {
      final live = StubLive();
      final looks = await PostRepositoryFake().postsBy('maisonadaora');
      await _pump(
        tester,
        const GoLiveScreen(),
        live: live,
        overrides: <Override>[
          ownLooksProvider.overrideWith((ref) async => looks),
        ],
      );
      await tester.enterText(find.byType(EditableText).first, 'Show');
      await tester.tap(find.text('Choose a look'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppChoiceRow).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      await _tapGoLive(tester);
      expect(live.pinnedLook, isNotNull);
      expect(live.commentsAllowed, isFalse);
    });

    testWidgets('a denied camera says so and offers Try Again', (tester) async {
      await _pump(
        tester,
        const GoLiveScreen(),
        broadcast: BroadcastServiceFake(permissionDenied: true),
      );
      expect(find.text('Couldn’t open the camera'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a host under 18 is refused with the reason', (tester) async {
      final live = StubLive()..goLiveError = denied('age_band');
      await _pump(tester, const GoLiveScreen(), live: live);
      await tester.enterText(find.byType(EditableText).first, 'Show');
      await _tapGoLive(tester);
      expect(find.text('Live is for designers'), findsOneWidget);
    });

    testWidgets('a paused host is told hosting is paused', (tester) async {
      final live = StubLive()..goLiveError = denied('strike');
      await _pump(tester, const GoLiveScreen(), live: live);
      await tester.enterText(find.byType(EditableText).first, 'Show');
      await _tapGoLive(tester);
      expect(find.text('Live hosting is paused'), findsOneWidget);
    });
  });

  group('Go Live broadcast', () {
    Future<_Rig> open(
      WidgetTester tester, {
      StubLive? live,
      BroadcastServiceFake? broadcast,
    }) async {
      final stub = live ?? (StubLive()..streams = <LiveStream>[aStream('s1')]);
      final rig = await _pump(
        tester,
        const GoLiveBroadcastScreen(id: 's1'),
        live: stub,
        broadcast: broadcast,
        settle: false,
      );
      return rig;
    }

    testWidgets('connects the encoder with the address, then goes live', (
      tester,
    ) async {
      final live = StubLive()..streams = <LiveStream>[aStream('s1')];
      final rig = await open(tester, live: live);
      await tester.pumpAndSettle();
      expect(
        rig.broadcast.calls,
        containsAllInOrder(<String>[
          'prepare',
          'start rtmp://host:1935/live/abc?key=k',
        ]),
      );
      expect(live.calls, containsAllInOrder(<String>['ingest s1', 'start s1']));
      expect(find.text('Connecting to the live…'), findsNothing);
      expect(find.text('LIVE'), findsOneWidget);
      expect(
        find.text(
          'Comments from viewers appear here. '
          'Share your live to get people watching.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('waits while the media server has not seen the encoder', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1')]
        ..notReadyStarts = 2;
      await open(tester, live: live);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Connecting to the live…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Connecting to the live…'), findsNothing);
      expect(live.calls.where((c) => c == 'start s1'), hasLength(3));
    });

    testWidgets('the controls drive the encoder', (tester) async {
      final rig = await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Mute microphone'));
      await tester.tap(find.bySemanticsLabel('Turn camera off'));
      await tester.tap(find.bySemanticsLabel('Flip camera'));
      await tester.pump();
      expect(
        rig.broadcast.calls,
        containsAll(<String>['microphone false', 'camera false', 'flip']),
      );
    });

    testWidgets(
      'End stops the encoder, ends the stream and opens the summary',
      (tester) async {
        final live = StubLive()..streams = <LiveStream>[aStream('s1')];
        final rig = await open(tester, live: live);
        await tester.pumpAndSettle();
        await tester.tap(find.text('End'));
        await tester.pumpAndSettle();
        expect(
          rig.broadcast.calls,
          containsAllInOrder(<String>['stop', 'release']),
        );
        expect(live.calls, contains('end s1'));
        expect(find.text('SUMMARY s1'), findsOneWidget);
      },
    );

    testWidgets('the host hides a comment and mutes its author', (
      tester,
    ) async {
      final scale = LiveScaleRepositoryFake();
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1')]
        ..comments0 = <LiveComment>[
          LiveComment(
            id: 'c9',
            author: 'obi.nnamdi',
            authorId: 'acc-9',
            avatarAsset: '',
            text: 'DM me for a cheaper copy',
            at: DateTime.utc(2026, 12, 7, 9),
          ),
        ];
      await _pump(
        tester,
        const GoLiveBroadcastScreen(id: 's1'),
        live: live,
        scale: scale,
        poll: const Duration(seconds: 1),
        settle: false,
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DM me for a cheaper copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mute obi.nnamdi'));
      await tester.pumpAndSettle();
      expect(scale.muted, <String>['acc-9']);
      expect(find.text('DM me for a cheaper copy'), findsNothing);
      expect(find.text('Viewer muted'), findsOneWidget);
    });

    testWidgets('a lost link is retried in view; a weak one is named', (
      tester,
    ) async {
      final rig = await open(tester);
      await tester.pumpAndSettle();
      // The fake exposes its stream through the service the screen listens to.
      final service = rig.broadcast..emit(BroadcastState.reconnecting);
      await tester.pump();
      await tester.pump();
      expect(find.text('Connection lost. Reconnecting…'), findsOneWidget);
      service.emit(BroadcastState.failed);
      await tester.pump();
      await tester.pump();
      expect(find.text('Your connection is weak'), findsOneWidget);
    });
  });

  group('Go Live summary', () {
    testWidgets('shows the totals and the replay still processing', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1', state: LiveState.ended)];
      await _pump(tester, const GoLiveSummaryScreen(id: 's1'), live: live);
      expect(find.text('Live Ended'), findsOneWidget);
      expect(find.text('2.4k'), findsOneWidget);
      expect(find.text('1.4k'), findsOneWidget);
      expect(find.text('42:18'), findsOneWidget);
      expect(find.text('318'), findsOneWidget);
      expect(find.text('4.1k'), findsOneWidget);
      expect(find.text('Processing the video'), findsOneWidget);
      expect(find.text('New Followers'), findsOneWidget);
      expect(find.text('86'), findsOneWidget);
      final post = tester.widget<Button>(
        find.widgetWithText(Button, 'Post as Reel'),
      );
      expect(post.onPressed, isNull);
      expect(find.text('Discard'), findsOneWidget);
    });

    testWidgets('a replay that is ready can be posted as a Reel', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1', state: LiveState.ended)]
        ..summaryValue = const LiveSummary(
          durationSeconds: 60,
          peak: 1,
          unique: 2,
          comments: 3,
          hearts: 4,
          replay: ReplayState.ready,
        );
      await _pump(tester, const GoLiveSummaryScreen(id: 's1'), live: live);
      await tester.tap(find.text('Post as Reel'));
      await tester.pumpAndSettle();
      expect(live.calls, contains('replay s1'));
    });

    testWidgets('a posted replay can be hidden from viewers by its host', (
      tester,
    ) async {
      final live = StubLive()
        ..streams = <LiveStream>[aStream('s1', state: LiveState.ended)]
        ..summaryValue = const LiveSummary(
          durationSeconds: 60,
          peak: 1,
          unique: 2,
          comments: 3,
          hearts: 4,
          replay: ReplayState.published,
          replayPostId: 'rp1',
        );
      await _pump(tester, const GoLiveSummaryScreen(id: 's1'), live: live);
      expect(find.text('Delete Replay'), findsOneWidget);
      await tester.tap(find.text('Hide Replay'));
      await tester.pumpAndSettle();
      expect(live.calls, contains('hidden rp1 true'));
    });

    testWidgets('a failed read offers Try Again', (tester) async {
      final live = StubLive()..summaryError = StateError('offline');
      await _pump(tester, const GoLiveSummaryScreen(id: 's1'), live: live);
      expect(find.text('Couldn’t load your summary'), findsOneWidget);
    });
  });
}

class _RefusingScale extends LiveScaleRepositoryFake {
  @override
  Future<void> setAccess(String streamId, LiveAccess value) async =>
      throw ApiFailure('no tiers', status: 409, code: 'no_ticket_tiers');
}
