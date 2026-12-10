import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/live_scale_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/reduced_motion.dart';

Future<LiveScaleRepositoryFake> _pump(
  WidgetTester tester,
  Widget child, {
  LiveScaleRepositoryFake? repo,
  Brightness brightness = Brightness.light,
}) async {
  disableTestAnimations(tester);
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = repo ?? LiveScaleRepositoryFake(looks: sampleRunwayLooks);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        liveScaleRepositoryProvider.overrideWithValue(fake),
      ],
      child: MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.dark()
            : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return fake;
}

void main() {
  group('LiveLookRail', () {
    testWidgets('lists the running order and marks the look on now', (
      tester,
    ) async {
      await _pump(tester, const LiveLookRail(streamId: 's1'));
      expect(find.text('Agbada Suit · £240'), findsOneWidget);
      expect(find.text('On now · Lace Gown · £185'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(-400, 0));
      await tester.pump();
      expect(find.text('Lace Aso Ebi'), findsOneWidget);
    });

    testWidgets('shows the pinned look when the show has no running order', (
      tester,
    ) async {
      await _pump(
        tester,
        const LiveLookRail(streamId: 's1', fallback: Text('pinned look')),
        repo: LiveScaleRepositoryFake(),
      );
      expect(find.text('pinned look'), findsOneWidget);
    });

    testWidgets('draws nothing with no order and no pinned look', (
      tester,
    ) async {
      await _pump(
        tester,
        const LiveLookRail(streamId: 's1'),
        repo: LiveScaleRepositoryFake(),
      );
      expect(find.byType(ListView), findsNothing);
    });
  });

  group('liveLookLabel', () {
    test('prices a look and shortens a long name', () {
      const long = LiveLook(
        id: 'a',
        postId: 'p',
        caption: 'A very long name for one lovely gown\nsecond line',
        designerName: 'D',
        priceMinor: 1000,
        currency: 'GBP',
      );
      expect(liveLookLabel(long), 'A very long name for on… · £10');
      const free = LiveLook(
        id: 'b',
        postId: 'p',
        caption: 'Cape',
        designerName: 'D',
      );
      expect(liveLookLabel(free), 'Cape');
    });
  });

  group('LiveLoadNotice', () {
    testWidgets('says nothing in a normal room', (tester) async {
      await _pump(tester, const LiveLoadNotice(load: LiveLoad.normal));
      expect(find.byKey(const Key('live-load-notice')), findsNothing);
    });

    for (final c in <(LiveChatMode, LiveLoadLevel, String)>[
      (LiveChatMode.open, LiveLoadLevel.busy, 'A busy room: chat is slower'),
      (
        LiveChatMode.followers,
        LiveLoadLevel.heavy,
        'A full room: only followers and ticket holders can chat',
      ),
      (
        LiveChatMode.closed,
        LiveLoadLevel.overflow,
        'A very full room: chat is closed, the show keeps playing',
      ),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('${c.$2.name} room in ${brightness.name}', (tester) async {
          await _pump(
            tester,
            LiveLoadNotice(
              load: LiveLoad(level: c.$2, chat: c.$1),
            ),
            brightness: brightness,
          );
          expect(find.text(c.$3), findsOneWidget);
        });
      }
    }
  });

  group('HostRunwayControls', () {
    testWidgets('shows the look after the current one and says so', (
      tester,
    ) async {
      final repo = await _pump(
        tester,
        const HostRunwayControls(streamId: 's1', startedAt: null),
      );
      expect(find.text('On the runway: Lace Gown'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Show next look'));
      await tester.pump();
      await tester.pump();
      expect(repo.shown, <String>['look-3']);
      expect(find.text('Look shown to viewers'), findsOneWidget);
    });

    testWidgets(
      'clips the last 30 seconds of a stream that began a minute ago',
      (tester) async {
        final repo = await _pump(
          tester,
          HostRunwayControls(
            streamId: 's1',
            startedAt: DateTime.now().subtract(const Duration(seconds: 90)),
          ),
        );
        await tester.tap(find.bySemanticsLabel('Clip the last 30 seconds'));
        await tester.pump();
        await tester.pump();
        expect(repo.clips, hasLength(1));
        expect(repo.clips.single.$2 - repo.clips.single.$1, 30);
        expect(repo.clips.single.$2, inInclusiveRange(90, 92));
        expect(find.text('Clipping the last 30 seconds'), findsOneWidget);
      },
    );

    testWidgets('a show with no looks has nothing to advance', (tester) async {
      await _pump(
        tester,
        const HostRunwayControls(streamId: 's1', startedAt: null),
        repo: LiveScaleRepositoryFake(),
      );
      expect(find.text('On the runway: Lace Gown'), findsNothing);
      await tester.tap(
        find.bySemanticsLabel('Show next look'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(find.text('Look shown to viewers'), findsNothing);
    });
  });
}
