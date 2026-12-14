import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';

/// What a paged fake was asked for: the cursor of every read, and a cursor
/// whose read fails once.
class PageScript {
  final List<String?> asked = <String?>[];

  /// The read of this cursor throws, once.
  String? failOnce;

  /// One page of [all] at [cursor], logged; throws once at [failOnce].
  PagedPage<T> serve<T>(List<T> all, String? cursor) {
    asked.add(cursor);
    if (cursor != null && cursor == failOnce) {
      failOnce = null;
      throw StateError('offline');
    }
    return pageOfList(all, cursor);
  }
}

/// [count] copies of [base], each with its own id.
List<Post> manyPosts(Post base, {int count = 45}) => <Post>[
  for (var i = 0; i < count; i++) base.copyWith(id: 'paged-$i'),
];

/// [count] copies of [base], each with its own id.
List<Reel> manyReels(Reel base, {int count = 45}) => <Reel>[
  for (var i = 0; i < count; i++)
    Reel(
      id: 'paged-reel-$i',
      designer: base.designer,
      displayName: base.displayName,
      avatarAsset: base.avatarAsset,
      caption: base.caption,
      posterAsset: base.posterAsset,
      durationMs: base.durationMs,
      likes: base.likes,
      comments: base.comments,
      reposts: base.reposts,
      shares: base.shares,
      createdAt: base.createdAt,
    ),
];

/// The sample world's posts, 45 of them in every list a screen pages, each
/// list with its own [PageScript].
class PagedPosts extends PostRepositoryFake {
  PagedPosts({super.now});

  final PageScript explore = PageScript();
  final PageScript designers = PageScript();
  final PageScript looks = PageScript();
  final PageScript saved = PageScript();
  final PageScript reposts = PageScript();
  final PageScript tagged = PageScript();

  /// How many times a profile header was read.
  int profileReads = 0;

  List<Post>? _many;

  Future<List<Post>> _posts() async => _many ??= manyPosts(
    (await super.postsBy('maisonadaora')).first,
  );

  @override
  Future<PagedPage<Post>> explorePage({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
    String? cursor,
  }) async {
    // The Home feed's For You reads this too, without the near-me ranking.
    if (!nearMe) return super.explorePage(query: query, cursor: cursor);
    return explore.serve(await _posts(), cursor);
  }

  @override
  Future<PagedPage<DesignerSummary>> designersPage(
    String query, {
    String? cursor,
  }) async {
    final base = (await super.designersPage('a')).items.first;
    return designers.serve(<DesignerSummary>[
      for (var i = 0; i < 45; i++) base.copyWith(username: 'designer.$i'),
    ], cursor);
  }

  @override
  Future<PublicProfile> publicProfile(String username) {
    profileReads++;
    return super.publicProfile(username);
  }

  @override
  Future<PagedPage<Post>> postsPage(String username, {String? cursor}) async =>
      looks.serve(await _posts(), cursor);

  @override
  Future<PagedPage<Post>> savedPostsPage({String? cursor}) async =>
      saved.serve(await _posts(), cursor);

  @override
  Future<PagedPage<Post>> repostsPage(
    String username, {
    String? cursor,
  }) async => reposts.serve(await _posts(), cursor);

  @override
  Future<PagedPage<Post>> taggedPage(String username, {String? cursor}) async =>
      tagged.serve(await _posts(), cursor);
}

/// The sample world's Reels, 45 of them in each list a screen pages.
class PagedReels extends ReelRepositoryFake {
  final PageScript forYou = PageScript();
  final PageScript following = PageScript();
  final PageScript profile = PageScript();

  List<Reel>? _many;

  Future<List<Reel>> _reels() async => _many ??= manyReels(
    (await super.reelsPage()).items.first,
  );

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) async => (following ? this.following : forYou).serve(
    await _reels(),
    cursor,
  );

  @override
  Future<PagedPage<Reel>> viewsPage(String username, {String? cursor}) async =>
      profile.serve(await _reels(), cursor);
}
