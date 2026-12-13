import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';

/// The TEST_MODE story fake over the sample world. Its clock defaults to
/// the fixed sample instant; items past `expiresAt` are never returned.
class StoryRepositoryFake implements StoryRepository {
  StoryRepositoryFake({
    DateTime Function()? now,
    this.viewer = 'temi.adeyemi',
    this.states = '',
    this.stateOf,
  }) : _now = now ?? (() => sampleNow) {
    for (final s in sampleStories) {
      final person = sampleOf(s.author);
      _items.add(
        StoryItem(
          id: s.id,
          author: s.author,
          displayName: person.displayName,
          avatarAsset: person.avatarAsset,
          mediaAsset: sampleLookAsset(s.still),
          createdAt: s.createdAt,
          expiresAt: s.expiresAt,
          caption: s.caption,
          lookPostId: s.lookPostId,
          sponsoredCampaignId: s.sponsoredCampaignId,
          lookLabel: _lookLabel(s.lookPostId),
          viewCount: s.author == viewer ? s.viewers.length : null,
          video: s.video,
          duration: s.video ? const Duration(seconds: 8) : null,
          seen: s.seen,
          isOwn: s.author == viewer,
        ),
      );
    }
  }

  final DateTime Function() _now;

  /// The signed-in username.
  final String viewer;

  /// Phone pictures of the states, from the `SAMPLE_STORIES` define: `loading`
  /// never answers a group, `error` fails it, `noaccess` is a story that is
  /// gone; `viewers-loading`, `viewers-empty` and `viewers-error` do the same
  /// for the viewers sheet; `post-uploading`, `post-safety-starting`,
  /// `post-checking`, `post-error`, `post-noaccess` and `post-limit` hold or
  /// refuse a posting story.
  final String states;

  /// Reads the state on each call instead of [states] (the phone proof seam).
  final String Function()? stateOf;

  String get _state => stateOf?.call() ?? states;

  /// "Ankara Suit · £85" for the look behind [postId].
  static String? _lookLabel(String? postId) {
    if (postId == null) return null;
    final post = samplePosts.where((p) => p.id == postId).firstOrNull;
    final name = post?.lookName;
    return name == null ? null : '$name · ${post!.price.text}';
  }

  final List<StoryItem> _items = <StoryItem>[];
  final Map<String, List<StoryViewer>> _viewers = <String, List<StoryViewer>>{};

  List<StoryItem> get _live =>
      _items.where((i) => !i.expiredAt(_now())).toList();

  @override
  Future<List<StoryTrayEntry>> tray() async {
    final live = _live.where((i) => !i.sponsored).toList();
    final byAuthor = <String, List<StoryItem>>{};
    for (final item in live) {
      byAuthor.putIfAbsent(item.author, () => <StoryItem>[]).add(item);
    }
    StoryTrayEntry entry(String user, StoryTrayKind kind, {String? stream}) {
      final person = sampleOf(user);
      return StoryTrayEntry(
        username: user,
        displayName: person.displayName,
        avatarAsset: person.avatarAsset,
        kind: kind,
        liveStreamId: stream,
        hasStory: kind == StoryTrayKind.own && byAuthor.containsKey(user),
      );
    }

    final out = <StoryTrayEntry>[
      for (final stream in sampleLiveStreams.where((l) => l.state == 'live'))
        entry(stream.host, StoryTrayKind.live, stream: stream.id),
      entry(viewer, StoryTrayKind.own),
    ];
    final others = byAuthor.keys.where((u) => u != viewer).toList()
      ..sort((a, b) {
        final unseenA = byAuthor[a]!.any((i) => !i.seen);
        final unseenB = byAuthor[b]!.any((i) => !i.seen);
        return unseenA == unseenB ? a.compareTo(b) : (unseenA ? -1 : 1);
      });
    for (final user in others) {
      if (out.any((e) => e.username == user)) continue;
      final unseen = byAuthor[user]!.any((i) => !i.seen);
      out.add(entry(user, unseen ? StoryTrayKind.unseen : StoryTrayKind.seen));
    }
    return out;
  }

  @override
  Future<StoryGroup> group(String username) async {
    final own = username == viewer;
    final states = _state;
    if (states == 'loading' && !own || states == 'own-loading' && own) {
      return Completer<StoryGroup>().future;
    }
    if (states == 'error' && !own || states == 'own-error' && own) {
      throw StateError('offline');
    }
    if (states == 'noaccess' && !own) throw NotFoundError('gone');
    final items = _live.where((i) => i.author == username).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return StoryGroup(username: username, items: items);
  }

  @override
  Future<void> markSeen(String itemId) async {
    final i = _items.indexWhere((e) => e.id == itemId);
    if (i >= 0) _items[i] = _items[i].copyWith(seen: true);
  }

  @override
  Future<PagedPage<StoryViewer>> viewersPage(
    String itemId, {
    String? cursor,
  }) async {
    switch (_state) {
      case 'viewers-loading':
        return Completer<PagedPage<StoryViewer>>().future;
      case 'viewers-empty':
        return const PagedPage<StoryViewer>(<StoryViewer>[]);
      case 'viewers-error':
        throw StateError('offline');
    }
    return pageOfList(_viewersOf(itemId), cursor);
  }

  List<StoryViewer> _viewersOf(String itemId) {
    final cached = _viewers[itemId];
    if (cached != null) return cached;
    final sample = sampleStories.firstWhere(
      (s) => s.id == itemId,
      orElse: () => const SampleStoryItem(
        id: '',
        author: '',
        still: '',
        postedAgo: Duration.zero,
      ),
    );
    return <StoryViewer>[
      for (var i = 0; i < sample.viewers.length; i++)
        StoryViewer(
          username: sample.viewers[i],
          displayName: sampleOf(sample.viewers[i]).displayName,
          avatarAsset: sampleOf(sample.viewers[i]).avatarAsset,
          seenAt: sampleAgo(Duration(minutes: 5 + i * 17)),
          reaction: i == 0 ? '🔥' : null,
          replied: i == 1,
        ),
    ];
  }

  @override
  Future<StoryItem> post({
    required String mediaAsset,
    String? caption,
    String? lookPostId,
    StoryAudience audience = StoryAudience.followers,
    void Function(StoryPostStage stage, double? fraction)? onStage,
  }) async {
    switch (_state) {
      case 'post-uploading':
        onStage?.call(StoryPostStage.uploading, 0.42);
        return Completer<StoryItem>().future;
      case 'post-checking':
        onStage?.call(StoryPostStage.checking, null);
        return Completer<StoryItem>().future;
      case 'post-safety-starting':
        onStage?.call(StoryPostStage.uploading, 1);
        onStage?.call(StoryPostStage.safetyStarting, null);
        return Completer<StoryItem>().future;
      case 'post-error':
        onStage?.call(StoryPostStage.checking, null);
        throw ApiFailure('refused', status: 422, code: 'refused');
      case 'post-noaccess':
        throw NoAccessError('forbidden');
      case 'post-limit':
        throw RateLimitedError('limit');
    }
    for (final share in <double>[0.2, 0.55, 0.9]) {
      onStage?.call(StoryPostStage.uploading, share);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    onStage?.call(StoryPostStage.checking, null);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final person = sampleOf(viewer);
    final now = _now();
    final item = StoryItem(
      id: 'story-own-${_items.length + 1}',
      author: viewer,
      displayName: person.displayName,
      avatarAsset: person.avatarAsset,
      mediaAsset: mediaAsset,
      createdAt: now,
      expiresAt: now.add(const Duration(hours: 24)),
      caption: caption,
      lookPostId: lookPostId,
      lookLabel: _lookLabel(lookPostId),
      viewCount: 0,
      isOwn: true,
    );
    _items.add(item);
    return item;
  }

  @override
  Future<void> reply(String itemId, {String? body, String? reaction}) async {
    if (!_items.any((i) => i.id == itemId && !i.expiredAt(_now()))) {
      throw NotFoundError('story_expired');
    }
  }

  @override
  Future<void> delete(String itemId) async {
    _items.removeWhere((i) => i.id == itemId && i.isOwn);
  }
}
