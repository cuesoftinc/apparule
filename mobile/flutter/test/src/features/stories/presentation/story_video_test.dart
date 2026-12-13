import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

const String _clip = 'http://media.test/story-marchetti-2.mp4';

/// The sample stories with the second one served as a clip.
class _VideoStories extends StoryRepositoryFake {
  @override
  Future<StoryGroup> group(String username) async {
    final group = await super.group(username);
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
              videoUrl: _clip,
              duration: i.duration,
              seen: i.seen,
            )
          else
            i,
      ],
    );
  }
}

Future<void> _pump(WidgetTester tester, FakeReelVideos videos) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const StoryViewerScreen(username: 'sartoria.marchetti'),
    storyRepository: _VideoStories(),
    overrides: [videos.override],
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('a video story plays muted, with sound on the toggle', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    expect(videos.created, isEmpty, reason: 'the photo plays first');

    await tester.tapAt(const Offset(300, 300));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(videos.playing, hasLength(1));
    final clip = videos.playing.single;
    expect(clip.url.toString(), _clip);
    expect(clip.volume, 0);
    expect(clip.looping, isFalse);

    await tester.tap(find.bySemanticsLabel('Sound off'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(clip.volume, 1);

    final hold = await tester.startGesture(const Offset(300, 300));
    await tester.pump(const Duration(milliseconds: 700));
    expect(clip.playing, isFalse);
    await hold.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(clip.playing, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
