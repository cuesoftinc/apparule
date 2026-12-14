import 'dart:typed_data';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/reel_card.dart';
import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/visible_fraction.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

final Uint8List _pixel = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);

const String _old = 'http://media.test/old/master.m3u8';
const String _fresh = 'http://media.test/fresh/master.m3u8';

/// A video whose owner swaps its URL for a fresh one when asked, as the
/// feed and the Reels player do through the playlist provider.
class _Owner extends StatefulWidget {
  const _Owner({required this.staleAt, required this.fresh});

  final DateTime? staleAt;

  /// What a refresh brings back; null brings nothing.
  final String? fresh;

  @override
  State<_Owner> createState() => _OwnerState();
}

class _OwnerState extends State<_Owner> {
  String _url = _old;
  late DateTime? _staleAt = widget.staleAt;
  int refreshes = 0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 100,
    height: 177,
    child: ReelVideo(
      poster: MemoryImage(_pixel),
      url: _url,
      play: true,
      staleAt: _staleAt,
      onRefresh: () async {
        refreshes++;
        final fresh = widget.fresh;
        if (fresh != null) {
          setState(() {
            _url = fresh;
            _staleAt = DateTime.now().add(const Duration(minutes: 10));
          });
        }
      },
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 50)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final DateTime _longAgo = DateTime.now().subtract(const Duration(minutes: 20));

/// The sample Reels as a list read 20 minutes ago (an expired playlist),
/// and a server that answers each Reel again with a fresh one.
class _Expired extends ReelRepositoryFake {
  int reads = 0;

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) async {
    final page = await super.reelsPage(following: following, cursor: cursor);
    return PagedPage<Reel>(<Reel>[
      for (final r in page.items)
        r.copyWith(
          videoAsset: 'http://media.test/${r.id}/old.m3u8',
          fetchedAt: _longAgo,
        ),
    ], page.nextCursor);
  }

  @override
  Future<Reel> reel(String id) async {
    reads++;
    final r = await super.reel(id);
    return r.copyWith(
      videoAsset: 'http://media.test/$id/fresh.m3u8',
      fetchedAt: DateTime.now(),
    );
  }
}

class _ExpiredFeed implements FeedRepository {
  _ExpiredFeed(this.reels);

  final _Expired reels;

  @override
  Future<List<FeedItem>> forYou({int page = 0}) async => page > 0
      ? const <FeedItem>[]
      : <FeedItem>[
          FeedReelItem((await reels.reelsPage()).items.first),
        ];

  @override
  Future<List<FeedItem>> following({int page = 0}) => forYou(page: page);
}

void main() {
  group('an expired playlist URL', () {
    testWidgets('a stale URL is read again before a player opens', (
      tester,
    ) async {
      final videos = FakeReelVideos();
      await tester.pumpApp(
        _Owner(staleAt: _longAgo, fresh: _fresh),
        overrides: [videos.override],
      );
      await _settle(tester);

      expect(videos.of('old'), isEmpty, reason: 'never opens the stale URL');
      expect(videos.playing.single.url.toString(), _fresh);
    });

    testWidgets('a URL that fails to load is read again once, then plays', (
      tester,
    ) async {
      final videos = FakeReelVideos()..failing.add('old');
      await tester.pumpApp(
        const _Owner(staleAt: null, fresh: _fresh),
        overrides: [videos.override],
      );
      await _settle(tester);

      expect(videos.playing.single.url.toString(), _fresh);
      expect(find.bySemanticsLabel('Tap to retry'), findsNothing);
    });

    testWidgets('a read that brings nothing new shows the retry pill', (
      tester,
    ) async {
      final videos = FakeReelVideos();
      await tester.pumpApp(
        _Owner(staleAt: _longAgo, fresh: null),
        overrides: [videos.override],
      );
      // The same URL is tried once more after the read; it fails too.
      videos.failing.add('old');
      await _settle(tester);
      videos.failing.add('old');
      await _settle(tester);

      final owner = tester.state<_OwnerState>(find.byType(_Owner));
      expect(owner.refreshes, 1, reason: 'one read per URL, never a loop');
      expect(find.bySemanticsLabel('Tap to retry'), findsOneWidget);
    });

    testWidgets('the Reels tab reads an expired Reel again before it plays', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final videos = FakeReelVideos();
      final repository = _Expired();
      await tester.pumpApp(
        const ReelsScreen(),
        reelRepository: repository,
        overrides: [videos.override],
      );
      await _pumpFor(tester, const Duration(seconds: 1));

      expect(
        videos.created.where((c) => '${c.url}'.endsWith('old.m3u8')),
        isEmpty,
      );
      expect('${videos.playing.single.url}', endsWith('fresh.m3u8'));
      expect(repository.reads, greaterThan(0));
    });

    testWidgets('an opened Reel (a profile tile, a post, a link) does too', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final videos = FakeReelVideos();
      final repository = _Expired();
      final named = (await repository.reelsPage()).items.last;
      await tester.pumpApp(
        ReelsScreen(initialReelId: named.id, standalone: true),
        reelRepository: repository,
        overrides: [videos.override],
      );
      await _pumpFor(tester, const Duration(seconds: 1));

      expect(
        '${videos.playing.single.url}',
        'http://media.test/${named.id}/fresh.m3u8',
      );
    });

    testWidgets('the Home feed card reads an expired Reel again', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final videos = FakeReelVideos();
      final repository = _Expired();
      await pumpBootedApp(
        tester,
        settle: false,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        reelRepository: repository,
        feedRepository: _ExpiredFeed(repository),
        overrides: [videos.override],
      );
      await _pumpFor(tester, const Duration(seconds: 2));

      expect(
        videos.created.where((c) => '${c.url}'.endsWith('old.m3u8')),
        isEmpty,
      );
      expect('${videos.playing.single.url}', endsWith('fresh.m3u8'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the Sound Toggle rises clear of the bar over the list foot', (
    tester,
  ) async {
    const bar = 100.0;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final videos = FakeReelVideos();
    await tester.pumpApp(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 800),
          padding: EdgeInsets.only(bottom: bar),
        ),
        child: SizedBox(
          height: 800,
          child: ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              // The card's foot runs 150 px under the bar.
              const SizedBox(height: 350),
              SizedBox(
                height: 500,
                child: VisibleFraction(
                  builder: (context, fraction) => ReelCard(
                    video: ReelVideo(
                      poster: MemoryImage(_pixel),
                      url: _old,
                      play: fraction >= 0.5,
                    ),
                    duration: const Duration(seconds: 8),
                    onToggleSound: () {},
                  ),
                ),
              ),
              const SizedBox(height: 1000),
            ],
          ),
        ),
      ),
      overrides: [videos.override],
    );
    await _settle(tester);

    final toggle = tester.getRect(find.byType(SoundToggle));
    expect(toggle.bottom, lessThanOrEqualTo(800 - bar));
    expect(toggle.top, greaterThan(350), reason: 'still inside the card');

    // Scrolled so the whole card is clear, the toggle sits at the foot.
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await _settle(tester);
    final card = tester.getRect(find.byType(ReelCard));
    expect(
      tester.getRect(find.byType(SoundToggle)).bottom,
      closeTo(card.bottom - 4, 0.5),
    );
  });
}
