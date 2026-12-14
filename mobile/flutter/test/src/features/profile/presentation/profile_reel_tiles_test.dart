import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reposts holding a look and a Reel, as `GET /profiles/{u}/reposts` answers.
class _RepostsWithReel extends PostRepositoryFake {
  @override
  Future<PagedPage<Post>> repostsPage(String username, {String? cursor}) async {
    final look = Post(
      id: 'look-1',
      designer: const PostDesigner(
        id: 'des-1',
        username: 'maisonadaora',
        displayName: 'Maison Adaora',
      ),
      caption: 'Agbada set',
      styleTags: const <String>[],
      media: const <PostMedia>[],
      likeCount: 0,
      commentCount: 0,
      createdAt: DateTime.utc(2026, 12),
      currency: '',
    );
    return PagedPage<Post>(<Post>[
      look,
      look.copyWith(id: 'reel-1', reel: true),
    ]);
  }
}

void main() {
  // A Reel tile opens the Reels player on that Reel (`reelLocation`); a look
  // tile opens Post Detail. A reposted Reel must come through as a Reel.
  test('a reposted Reel is a Reel tile', () async {
    final container = ProviderContainer(
      overrides: [postRepositoryProvider.overrideWithValue(_RepostsWithReel())],
    );
    addTearDown(container.dispose);
    const key = (username: 'maisonadaora', tab: ProfileTab.reposts);
    final sub = container.listen(profileTilesProvider(key), (_, _) {});
    addTearDown(sub.close);

    final state = await container.read(profileTilesProvider(key).future);

    expect(state.items.map((t) => (t.id, t.reel)), <(String, bool)>[
      ('look-1', false),
      ('reel-1', true),
    ]);
  });
}
