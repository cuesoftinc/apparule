import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

const String _old = 'http://media.test/old/story.mp4';
const String _fresh = 'http://media.test/fresh/story.mp4';
const String _author = 'sartoria.marchetti';

/// The sample stories with the clip served at a signed URL: the first read
/// carries [_old], read [age] ago; a later read carries [fresh] (or [_old]
/// again when null), read now.
class _Signed extends StoryRepositoryFake {
  _Signed({required this.age, this.fresh = _fresh, this.onReread});

  final Duration age;
  final String? fresh;

  /// Runs on every read after the first.
  final void Function()? onReread;
  int reads = 0;

  @override
  Future<StoryGroup> group(String username) async {
    final group = await super.group(username);
    // The viewer also reads the next person's group ahead; only the opened
    // account's reads count.
    if (username != _author) return group;
    final first = reads++ == 0;
    if (!first) onReread?.call();
    return StoryGroup(
      username: group.username,
      items: <StoryItem>[
        for (final i in group.items)
          if (i.video)
            StoryItem(
              id: i.id,
              author: i.author,
              displayName: i.displayName,
              avatarAsset: i.avatarAsset,
              mediaAsset: i.mediaAsset,
              createdAt: i.createdAt,
              expiresAt: i.expiresAt,
              caption: i.caption,
              lookPostId: i.lookPostId,
              lookLabel: i.lookLabel,
              video: true,
              videoUrl: first ? _old : fresh ?? _old,
              duration: i.duration,
              seen: i.seen,
              fetchedAt: first ? DateTime.now().subtract(age) : DateTime.now(),
            )
          else
            i,
      ],
    );
  }
}

/// Opens the stories and taps on to the clip, the second item.
Future<void> _openClip(
  WidgetTester tester,
  _Signed stories,
  FakeReelVideos videos,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const StoryViewerScreen(username: _author),
    storyRepository: stories,
    overrides: [videos.override],
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(const Offset(300, 300));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Iterable<String> _urls(FakeReelVideos videos) =>
    videos.created.map((c) => '${c.url}');

void main() {
  testWidgets('a story clip whose URL went stale is read again before a '
      'player opens it', (tester) async {
    final videos = FakeReelVideos();
    final stories = _Signed(age: const Duration(minutes: 20));
    await _openClip(tester, stories, videos);

    expect(stories.reads, 2, reason: 'the group, then the stale clip');
    expect(_urls(videos), isNot(contains(_old)));
    expect(videos.playing.single.url.toString(), _fresh);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a story clip that fails to load is read again once, then '
      'plays', (tester) async {
    final videos = FakeReelVideos()..failing.add('old');
    final stories = _Signed(age: Duration.zero);
    await _openClip(tester, stories, videos);

    expect(stories.reads, 2, reason: 'the group, then the failed clip');
    expect(_urls(videos), <String>[_old, _fresh]);
    expect(videos.playing.single.url.toString(), _fresh);
    expect(find.text('Tap to retry'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a read that brings no new story clip shows the retry pill', (
    tester,
  ) async {
    final videos = FakeReelVideos()..failing.add('old');
    final stories = _Signed(
      age: Duration.zero,
      fresh: null,
      // The same URL is opened once more after the read; it fails too.
      onReread: () => videos.failing.add('old'),
    );
    await _openClip(tester, stories, videos);

    expect(stories.reads, 2, reason: 'one read, not a loop');
    expect(videos.playing, isEmpty);
    expect(find.text('Tap to retry'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
