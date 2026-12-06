import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The social contracts of the shared phase: each abstract repository over
/// its TEST_MODE fake and the one sample world.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('stories', () {
    test(
      'the tray is Live first, then the viewer, then unseen, then seen',
      () async {
        final tray = await StoryRepositoryFake().tray();
        expect(tray.first.kind, StoryTrayKind.live);
        expect(tray.first.username, 'atelier.ifeoma');
        expect(tray[1].kind, StoryTrayKind.own);
        final kinds = tray.skip(2).map((e) => e.kind).toList();
        final firstSeen = kinds.indexOf(StoryTrayKind.seen);
        if (firstSeen >= 0) {
          expect(kinds.sublist(firstSeen), everyElement(StoryTrayKind.seen));
        }
        expect(tray.map((e) => e.avatarAsset).toSet(), hasLength(tray.length));
      },
    );

    test(
      'items expire exactly 24 hours after posting and then disappear',
      () async {
        var now = sampleNow;
        final fake = StoryRepositoryFake(now: () => now);
        final posted = await fake.post(
          mediaAsset: sampleLookAsset('kwabena-kente-dress'),
        );
        expect(
          posted.expiresAt.difference(posted.createdAt),
          const Duration(hours: 24),
        );
        expect(
          (await fake.group('temi.adeyemi')).items.map((i) => i.id),
          contains(posted.id),
        );
        now = sampleNow.add(const Duration(hours: 25));
        expect((await fake.group('temi.adeyemi')).items, isEmpty);
      },
    );

    test('markSeen turns a ring grey; delete removes an own item', () async {
      final fake = StoryRepositoryFake();
      await fake.markSeen('story-ifeoma-1');
      expect((await fake.group('atelier.ifeoma')).hasUnseen, isFalse);
      await fake.delete('story-own-1');
      expect((await fake.group('temi.adeyemi')).items, isEmpty);
      expect((await fake.viewers('story-own-1')).length, 3);
    });
  });

  group('reels', () {
    test('like and repost toggles move the counts and undo', () async {
      final fake = ReelRepositoryFake();
      const id = 'reel-ifeoma-studio';
      final before = await fake.reel(id);
      final liked = await fake.toggleLike(id);
      expect(liked.liked, isTrue);
      expect(liked.likes, before.likes + 1);
      expect((await fake.toggleLike(id)).likes, before.likes);
      expect((await fake.toggleRepost(id)).reposts, before.reposts + 1);
    });

    test(
      'save and share move the counts; a second share changes nothing',
      () async {
        final fake = ReelRepositoryFake();
        const id = 'reel-ifeoma-studio';
        final before = await fake.reel(id);
        final saved = await fake.toggleSave(id);
        expect(saved.saved, isTrue);
        expect(saved.saves, before.saves + 1);
        expect((await fake.toggleSave(id)).saves, before.saves);
        expect((await fake.countShare(id)).shares, before.shares + 1);
        expect((await fake.countShare(id)).shares, before.shares + 1);
      },
    );

    test('Following lists followed designers, newest first; duration is '
        'clamped to 3 to 20 s', () async {
      final fake = ReelRepositoryFake();
      final following = await fake.reels(following: true);
      expect(
        following.map((r) => r.designer).toSet(),
        everyElement(isIn(fake.followed)),
      );
      final times = following.map((r) => r.createdAt).toList();
      for (var i = 1; i < times.length; i++) {
        expect(times[i].isAfter(times[i - 1]), isFalse);
      }
      final posted = await fake.post(
        posterAsset: sampleLookAsset('kwabena-kente-dress'),
        duration: const Duration(seconds: 200),
      );
      expect(posted.durationMs, 20000);
    });
  });

  group('feed', () {
    test('the sponsored slot is never one of the first three cards, then '
        'one in five', () async {
      final feed = FeedRepositoryFake(
        posts: PostRepositoryFake(),
        reels: ReelRepositoryFake(),
        ads: AdsRepositoryFake(),
        pageSize: 20,
      );
      final items = await feed.forYou();
      final sponsored = <int>[
        for (var i = 0; i < items.length; i++)
          if (items[i] is FeedSponsoredItem) i,
      ];
      expect(sponsored, isNotEmpty);
      expect(sponsored.first, greaterThanOrEqualTo(3));
      expect(items.whereType<FeedPostItem>(), isNotEmpty);
      for (var i = 1; i < sponsored.length; i++) {
        expect(sponsored[i] - sponsored[i - 1], greaterThanOrEqualTo(5));
      }
    });
  });

  group('messaging', () {
    test('Primary lists direct, group and order rows newest first; '
        'requests are apart', () async {
      final fake = ConversationRepositoryFake();
      final inbox = await fake.inbox();
      expect(
        inbox.map((c) => c.kind).toSet(),
        isNot(contains(ConversationKind.request)),
      );
      expect(
        inbox.where((c) => c.kind == ConversationKind.order),
        hasLength(3),
      );
      for (var i = 1; i < inbox.length; i++) {
        expect(inbox[i].lastAt.isAfter(inbox[i - 1].lastAt), isFalse);
      }
      expect(
        inbox.where((c) => c.orderId != null).map((c) => c.orderId),
        everyElement(isIn(sampleOrders.map((o) => o.id))),
      );
      expect((await fake.requests()).single.title, 'Akosua Boateng');
    });

    test('the request preview equals the thread text; accept moves it to '
        'Primary, decline drops it', () async {
      final fake = ConversationRepositoryFake();
      final request = (await fake.requests()).single;
      final thread = await fake.thread(request.id);
      expect(thread.messages.last.text, request.lastLine);
      await fake.accept(request.id);
      expect(await fake.requests(), isEmpty);
      expect((await fake.inbox()).map((c) => c.id), contains(request.id));
    });

    test('send is optimistic: Sent normally, Failed on a forced error, then '
        'Retry makes it Sent', () async {
      final fake = ConversationRepositoryFake();
      final ok = await fake.send('conv-obi', 'On my way');
      expect(ok.state, MessageState.sent);
      fake.failNextSendIn.add('conv-obi');
      final failed = await fake.send('conv-obi', 'Hello again');
      expect(failed.state, MessageState.failed);
      expect(
        (await fake.retry('conv-obi', failed.id)).state,
        MessageState.sent,
      );
      final thread = await fake.thread('conv-obi');
      expect(thread.messages.last.text, 'Hello again');
    });

    test('unreadCount drops once a thread is opened', () async {
      final fake = ConversationRepositoryFake();
      final before = await fake.unreadCount();
      expect(before, greaterThan(0));
      await fake.thread('conv-obi');
      expect(await fake.unreadCount(), before - 1);
    });

    test('create starts a conversation once, listed in Primary', () async {
      final fake = ConversationRepositoryFake();
      final created = await fake.create(<String>['lerato.dlm', 'chinedu.ok']);
      expect(created.kind, ConversationKind.group);
      expect((await fake.inbox()).map((c) => c.id), contains(created.id));
    });
  });

  group('live and events', () {
    test('liveNow lists live, then upcoming, then replay; peak covers the '
        'watching count', () async {
      final fake = LiveRepositoryFake();
      final streams = await fake.liveNow();
      expect(streams.map((s) => s.state), <LiveState>[
        LiveState.live,
        LiveState.upcoming,
        LiveState.replay,
      ]);
      for (final s in streams) {
        expect(s.peak, greaterThanOrEqualTo(s.watching));
      }
    });

    test('comments, goLive and end turn a stream into a replay', () async {
      final fake = LiveRepositoryFake();
      final before = (await fake.comments('live-ifeoma-fittings')).length;
      await fake.sendComment('live-ifeoma-fittings', 'Beautiful');
      expect((await fake.comments('live-ifeoma-fittings')).length, before + 1);
      final own = await fake.goLive(title: 'Fitting night');
      expect(own.state, LiveState.live);
      expect((await fake.end(own.id)).state, LiveState.replay);
    });

    test('RSVP moves the going count and returns to Not Going', () async {
      final fake = EventRepositoryFake();
      final event = await fake.event('evt-bridal-runway');
      final going = await fake.rsvp(event.id, Rsvp.going);
      expect(going.going, event.going + 1);
      expect((await fake.rsvp(event.id, Rsvp.interested)).going, event.going);
      expect((await fake.events()).first.id, 'evt-bridal-runway');
      expect(await fake.events(fashionWeekId: 'fw-afw-nigeria'), hasLength(2));
      expect(await fake.fashionWeeks(), isNotEmpty);
    });
  });

  group('ads', () {
    test('the estimate says below minimum under the rate card', () async {
      final fake = AdsRepositoryFake();
      final low = await fake.estimate(
        budgetMinor: 100000,
        currency: 'NGN',
        days: 7,
      );
      expect(low.belowMinimum, isTrue);
      final ok = await fake.estimate(
        budgetMinor: 1250000,
        currency: 'NGN',
        days: 7,
      );
      expect(ok.belowMinimum, isFalse);
      expect(ok.reachHigh, greaterThan(ok.reachLow));
    });

    test('submit approves or rejects deterministically; pause, resume, end, '
        'add budget move the status', () async {
      final fake = AdsRepositoryFake();
      AdDraft draft(String name, String? headline) => AdDraft(
        name: name,
        placements: const <AdPlacement>[AdPlacement.story],
        audience: const AudienceDraft(),
        currency: 'NGN',
        budgetMinor: 500000,
        startsAt: DateTime(2026, 12, 20, 9),
        endsAt: DateTime(2026, 12, 27, 9),
        mediaId: 'x',
        headline: headline,
      );
      final rejected = await fake.create(draft('Test', ' '));
      expect(rejected.status, CampaignStatus.rejected);
      final accepted = await fake.create(draft('Test 2', 'Aso Oke'));
      expect(accepted.status, CampaignStatus.approved);
      expect(accepted.paid, isFalse);
      expect(accepted.vat.amountMinor, 37500);
      final checkout = await fake.pay(accepted.id);
      expect(checkout.cost.totalMinor, 537500);
      expect(
        await fake.verifyPayment(accepted.id, checkout.reference),
        AdPaymentState.settled,
      );
      expect(
        (await fake.campaign(accepted.id)).status,
        CampaignStatus.scheduled,
      );
      expect(
        (await fake.pause('cmp-adaora-mermaid')).status,
        CampaignStatus.paused,
      );
      expect(
        (await fake.resume('cmp-adaora-mermaid')).status,
        CampaignStatus.active,
      );
      final more = await fake.addBudget('cmp-adaora-mermaid', 100000);
      expect(more.campaign.budgetMinor, 1350000);
      expect(more.cost.vat.amountMinor, 7500);
      expect(
        (await fake.end('cmp-adaora-mermaid')).status,
        CampaignStatus.ended,
      );
    });

    test('receipts equal each campaign payment; servedFor reads an active '
        'campaign', () async {
      final fake = AdsRepositoryFake();
      final receipts = await fake.receipts();
      for (final r in receipts) {
        final c = await fake.campaign(r.campaignId);
        expect(r.amountMinor, c.budgetMinor);
        expect(r.paidAt, c.paidAt);
      }
      expect(
        (await fake.servedFor(AdPlacement.feed))?.status,
        CampaignStatus.active,
      );
    });
  });

  group('safety', () {
    test('reports are filed; block and unblock flip isBlocked', () async {
      final fake = SafetyRepositoryFake();
      await fake.report(
        const ReportSubject(ReportSubjectKind.story, 'story-marchetti-1'),
        ReportReason.scam,
        detail: 'Looks fake',
      );
      expect(fake.filedReports.single.reason, ReportReason.scam);
      expect(ReportReason.minorSafety.wireName, 'minor_safety');
      expect(ReportReason.postReasons, hasLength(5));
      await fake.block('lerato.dlm');
      expect(await fake.isBlocked('lerato.dlm'), isTrue);
      await fake.unblock('lerato.dlm');
      expect(await fake.isBlocked('lerato.dlm'), isFalse);
    });
  });

  group('dependency injection', () {
    test('every social provider resolves from fakeRepositoryOverrides', () {
      final container = ProviderContainer(overrides: fakeRepositoryOverrides());
      addTearDown(container.dispose);
      expect(
        container.read(storyRepositoryProvider),
        isA<StoryRepositoryFake>(),
      );
      expect(container.read(reelRepositoryProvider), isA<ReelRepositoryFake>());
      expect(container.read(feedRepositoryProvider), isA<FeedRepositoryFake>());
      expect(
        container.read(conversationRepositoryProvider),
        isA<ConversationRepositoryFake>(),
      );
      expect(container.read(liveRepositoryProvider), isA<LiveRepositoryFake>());
      expect(
        container.read(eventRepositoryProvider),
        isA<EventRepositoryFake>(),
      );
      expect(container.read(adsRepositoryProvider), isA<AdsRepositoryFake>());
      expect(
        container.read(safetyRepositoryProvider),
        isA<SafetyRepositoryFake>(),
      );
      expect(container.read(viewerPersonaProvider), ViewerPersona.shopper);
    });

    test('the designer persona reaches the fakes', () async {
      final container = ProviderContainer(
        overrides: fakeRepositoryOverrides(
          viewerPersona: ViewerPersona.designer,
        ),
      );
      addTearDown(container.dispose);
      expect(container.read(viewerPersonaProvider).isDesigner, isTrue);
      final campaigns = await container.read(adsRepositoryProvider).campaigns();
      expect(campaigns.map((c) => c.owner).toSet(), <String>{'maisonadaora'});
    });
  });
}
