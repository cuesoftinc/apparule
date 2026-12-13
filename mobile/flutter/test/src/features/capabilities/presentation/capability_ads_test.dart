import 'dart:async';

import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_app.dart';

/// One capability, ads, hides the same thing everywhere: New Campaign, the
/// Boost Sheet, Boost Post and Boost Reel are offered only once the server
/// has said this session that ads are on, and only that answer says they are
/// off.
void main() {
  const adsOff = Capabilities(adsMedia: false);

  // Every way the server's answer can stand, by what it means.
  final reports = <String, Override>{
    'on': capabilitiesAre(Capabilities.all),
    'off': capabilitiesAre(adsOff),
    'first read running': capabilitiesAre(
      Capabilities.all,
      confirmed: false,
      settled: false,
    ),
    'Try Again running': capabilitiesAre(
      Capabilities.all,
      confirmed: false,
      reading: true,
    ),
    'read failed, on kept': capabilitiesAre(Capabilities.all, confirmed: false),
    'read failed, off kept': capabilitiesAre(adsOff, confirmed: false),
    'read failed, nothing kept': capabilitiesAre(null, confirmed: false),
  };

  void useWindow(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('the Ads Manager with no campaigns', () {
    Future<void> open(WidgetTester tester, Override report) async {
      useWindow(tester);
      await tester.pumpApp(
        const AdsManagerScreen(),
        adsRepository: _NoCampaigns(),
        overrides: <Override>[report],
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final MapEntry(key: name, value: report) in reports.entries) {
      testWidgets(name, (tester) async {
        await open(tester, report);
        final on = name == 'on';
        final off = name == 'off';
        final failed = name.startsWith('read failed');
        // With no campaign the empty state's own Boost a Look is the way in;
        // the page's New Campaign action waits for the first campaign.
        expect(find.text('New Campaign'), findsNothing);
        expect(find.text('Boost a Look'), on ? findsOneWidget : findsNothing);
        expect(
          find.text('Boosting posts isn’t available yet.'),
          off ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Couldn’t reach Apparule'),
          failed ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('No campaigns yet'),
          on || off ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('Try Again on the Ads Manager reads the server again', (
      tester,
    ) async {
      final source = ScriptedCapabilitiesSource(cached: Capabilities.all);
      await open(tester, capabilitiesFromSource(source));
      source.reads.single.completeError(StateError('offline'));
      await tester.pump();
      expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      expect(source.reads, hasLength(2));
      expect(find.text('Couldn’t reach Apparule'), findsNothing);
      source.reads.last.complete(Capabilities.all);
      await tester.pump();
      await tester.pump();
      expect(find.text('New Campaign'), findsNothing);
      expect(find.text('Boost a Look'), findsOneWidget);
    });
  });

  group('the Ads Manager with campaigns', () {
    for (final MapEntry(key: name, value: report) in reports.entries) {
      testWidgets(name, (tester) async {
        useWindow(tester);
        await tester.pumpApp(
          const AdsManagerScreen(),
          adsRepository: AdsRepositoryFake(),
          overrides: <Override>[report],
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (name == 'on') {
          // New Campaign ends the list, not pinned: scroll to it.
          await tester.scrollUntilVisible(
            find.text('New Campaign'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('New Campaign'), findsOneWidget);
        } else {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -3000),
          );
          await tester.pump();
          expect(find.text('New Campaign'), findsNothing);
        }
      });
    }
  });

  group('the Boost Sheet', () {
    for (final MapEntry(key: name, value: report) in reports.entries) {
      testWidgets(name, (tester) async {
        useWindow(tester);
        await tester.pumpApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  showBoostSheet(context, postId: 'post-iyabo-agbada-royal'),
                ),
                child: const Text('go'),
              ),
            ),
          ),
          overrides: <Override>[report],
        );
        await tester.tap(find.text('go'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        final on = name == 'on';
        final off = name == 'off';
        final failed = name.startsWith('read failed');
        expect(find.text('Total Budget'), on ? findsOneWidget : findsNothing);
        expect(
          find.text('Ads aren’t available yet'),
          off ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Couldn’t reach Apparule'),
          failed ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group("a designer's own post offers Boost Post", () {
    for (final MapEntry(key: name, value: report) in reports.entries) {
      testWidgets(name, (tester) async {
        useWindow(tester);
        await tester.pumpApp(
          SingleChildScrollView(
            child: PostFeedCard(post: _ownPost, ring: StoryRingKind.seen),
          ),
          signedInViewer: _designer(_ownPost.designer.username),
          overrides: <Override>[report],
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.bySemanticsLabel('More options'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Boost Post'),
          name == 'on' ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group("a designer's own Reel offers Boost Reel", () {
    for (final MapEntry(key: name, value: report) in reports.entries) {
      testWidgets(name, (tester) async {
        useWindow(tester);
        final first = (await ReelRepositoryFake().reelsPage()).items.first;
        await tester.pumpApp(
          const ReelsScreen(),
          reelRepository: ReelRepositoryFake(),
          signedInViewer: _designer(first.designer),
          overrides: <Override>[report],
        );
        // The Reels load, then who is signed in.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        if (name != 'on') {
          // Boost Reel is all an own Reel's ⋯ holds: no ⋯ at all.
          expect(find.bySemanticsLabel('More options'), findsNothing);
          return;
        }
        await tester.tap(find.bySemanticsLabel('More options'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Boost Reel'), findsOneWidget);
      });
    }

    // With ads off a Reel's ⋯ is drawn only once who is signed in is known:
    // drawn earlier, the viewer's own Reel would get a ⋯ that opens nothing.
    Future<(Completer<SignedInViewer>, String)> whileSignedInIsRead(
      WidgetTester tester,
    ) async {
      useWindow(tester);
      final first = (await ReelRepositoryFake().reelsPage()).items.first;
      final who = Completer<SignedInViewer>();
      await tester.pumpApp(
        ProviderScope(
          overrides: <Override>[
            signedInViewerProvider.overrideWith((ref) => who.future),
          ],
          child: const ReelsScreen(),
        ),
        reelRepository: ReelRepositoryFake(),
        overrides: <Override>[capabilitiesAre(adsOff)],
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('More options'), findsNothing);
      return (who, first.designer);
    }

    testWidgets('no Follow on any Reel until who is signed in is known', (
      tester,
    ) async {
      final (who, _) = await whileSignedInIsRead(tester);
      expect(find.text('Follow'), findsNothing);
      who.complete(_designer('someone.else'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Follow'), findsWidgets);
    });

    testWidgets('an own Reel never offers Follow', (tester) async {
      final (who, designer) = await whileSignedInIsRead(tester);
      who.complete(_designer(designer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Follow'), findsNothing);
    });

    testWidgets('ads off: no ⋯ until who is signed in is known, own Reel', (
      tester,
    ) async {
      final (who, designer) = await whileSignedInIsRead(tester);
      who.complete(_designer(designer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel('More options'), findsNothing);
    });

    testWidgets("ads off: someone else's Reel gets its ⋯ once known", (
      tester,
    ) async {
      final (who, _) = await whileSignedInIsRead(tester);
      who.complete(_designer('someone.else'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.bySemanticsLabel('More options'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Not Interested'), findsOneWidget);
      expect(find.text('Report Post'), findsOneWidget);
      expect(find.text('Boost Reel'), findsNothing);
    });

    testWidgets('a ⋯ drawn before ads turned off never opens Boost Reel', (
      tester,
    ) async {
      useWindow(tester);
      final first = (await ReelRepositoryFake().reelsPage()).items.first;
      final server = ChangingCapabilities(CapabilityReport.everything);
      await tester.pumpApp(
        const ReelsScreen(),
        reelRepository: ReelRepositoryFake(),
        signedInViewer: _designer(first.designer),
        overrides: <Override>[changingCapabilities(server)],
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('More options'), findsOneWidget);
      // The server turns ads off; the ⋯ still on screen is tapped before
      // the next frame takes it away.
      server.answer(
        const CapabilityReport(known: adsOff, confirmed: true, settled: true),
      );
      await tester.tap(find.bySemanticsLabel('More options'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Boost Reel'), findsNothing);
      expect(find.text('Report Post'), findsNothing);
      expect(find.bySemanticsLabel('More options'), findsNothing);
    });
  });
}

/// A designer with no campaigns yet.
class _NoCampaigns extends AdsRepositoryFake {
  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) async =>
      const <Campaign>[];
}

/// The signed-in adult designer [username], who may advertise.
SignedInViewer _designer(String username) => SignedInViewer(
  id: 'acct-$username',
  username: username,
  displayName: username,
  isDesigner: true,
  isAdult: true,
);

final Post _ownPost = Post(
  id: 'post-own',
  designer: const PostDesigner(
    id: 'd-own',
    username: 'maisonadaora',
    displayName: 'Maison Adaora',
  ),
  caption: 'Corset gown',
  currency: 'GBP',
  styleTags: const <String>[],
  media: const <PostMedia>[PostMedia(url: '/missing.jpg', altText: 'Gown')],
  likeCount: 3,
  commentCount: 1,
  createdAt: DateTime(2026, 12),
);
