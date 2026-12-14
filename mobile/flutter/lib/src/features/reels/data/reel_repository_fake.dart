import 'dart:async' show Completer;
import 'dart:math';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';

/// The TEST_MODE Reel fake over the sample world.
class ReelRepositoryFake implements ReelRepository {
  ReelRepositoryFake({
    this.viewer = 'temi.adeyemi',
    this.states = false,
    this.postStates = '',
    this.postStateOf,
    this.followed = const <String>{
      'atelier.ifeoma',
      'sartoria.marchetti',
      'kemi.asoebi',
      'maisonadaora',
      'yabathreadclub',
    },
  }) {
    for (final r in sampleReels) {
      final person = sampleOf(r.designer);
      _reels.add(
        Reel(
          id: r.id,
          designer: r.designer,
          displayName: person.displayName,
          avatarAsset: person.avatarAsset,
          caption: r.caption,
          posterAsset: sampleLookAsset(r.poster),
          durationMs: r.durationMs,
          likes: r.likes,
          comments: r.commentCount,
          reposts: r.reposts,
          shares: r.shares,
          views: r.views,
          saves: r.saves,
          createdAt: r.createdAt,
          lookPostId: r.lookPostId,
          lookLabel: _lookLabel(r.lookPostId),
          audioLabel: 'Original audio · ${person.displayName}',
        ),
      );
    }
  }

  /// "Ankara Suit · £85" for the look behind [postId].
  static String? _lookLabel(String? postId) {
    if (postId == null) return null;
    final post = samplePosts.where((p) => p.id == postId).firstOrNull;
    final name = post?.lookName;
    return name == null ? null : '$name · ${post!.price.text}';
  }

  final String viewer;
  final Set<String> followed;

  /// Phone pictures of the Loading, Error and Empty states: Reels never
  /// answers, Following fails once and then answers empty.
  final bool states;

  /// Phone pictures of a Reel being posted: `post-uploading`,
  /// `post-safety-starting` and `post-checking` hold the post, `post-error`
  /// and `post-noaccess` refuse it.
  final String postStates;

  /// Reads the post state on each call instead of [postStates].
  final String Function()? postStateOf;
  bool _failed = false;
  final Set<String> _shared = <String>{};
  final List<Reel> _reels = <Reel>[];

  List<Reel> get _sorted =>
      List<Reel>.of(_reels)..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) async {
    if (states) {
      if (!following) return Completer<PagedPage<Reel>>().future;
      if (!_failed) {
        _failed = true;
        throw StateError('Reels unavailable');
      }
      return const PagedPage<Reel>(<Reel>[]);
    }
    return pageOfList(
      following
          ? _sorted.where((r) => followed.contains(r.designer)).toList()
          : _sorted,
      cursor,
    );
  }

  @override
  Future<Reel> reel(String id) async => _reels.firstWhere(
    (r) => r.id == id,
    orElse: () => throw NotFoundError('No Reel $id'),
  );

  Reel _replace(String id, Reel Function(Reel r) change) {
    final i = _reels.indexWhere((r) => r.id == id);
    return _reels[i] = change(_reels[i]);
  }

  @override
  Future<Reel> setLiked(String id, {required bool on}) async => _replace(
    id,
    (r) => r.liked == on
        ? r
        : r.copyWith(liked: on, likes: max(0, r.likes + (on ? 1 : -1))),
  );

  @override
  Future<Reel> setReposted(String id, {required bool on}) async => _replace(
    id,
    (r) => r.reposted == on
        ? r
        : r.copyWith(reposted: on, reposts: max(0, r.reposts + (on ? 1 : -1))),
  );

  @override
  Future<Reel> setSaved(String id, {required bool on}) async => _replace(
    id,
    (r) => r.saved == on
        ? r
        : r.copyWith(saved: on, saves: max(0, r.saves + (on ? 1 : -1))),
  );

  @override
  Future<Reel> countShare(String id) async => _replace(
    id,
    (r) => _shared.add(id) ? r.copyWith(shares: r.shares + 1) : r,
  );

  @override
  Future<Reel> post({
    required Duration duration,
    String? posterAsset,
    String? videoPath,
    String? caption,
    Post? look,
    ClipChoices? choices,
    void Function(ReelPostStage stage, double? fraction)? onStage,
  }) async {
    switch (postStateOf?.call() ?? postStates) {
      case 'post-uploading':
        onStage?.call(ReelPostStage.uploading, 0.42);
        return Completer<Reel>().future;
      case 'post-checking':
        onStage?.call(ReelPostStage.checking, null);
        return Completer<Reel>().future;
      case 'post-safety-starting':
        onStage?.call(ReelPostStage.uploading, 1);
        onStage?.call(ReelPostStage.safetyStarting, null);
        return Completer<Reel>().future;
      case 'post-error':
        onStage?.call(ReelPostStage.checking, null);
        throw ApiFailure('refused', status: 422, code: 'refused');
      case 'post-noaccess':
        throw NoAccessError('forbidden');
    }
    for (final share in <double>[0.2, 0.55, 0.9]) {
      onStage?.call(ReelPostStage.uploading, share);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    onStage?.call(ReelPostStage.checking, null);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final person = sampleOf(viewer);
    final reel = Reel(
      id: 'reel-own-${_reels.length + 1}',
      designer: viewer,
      displayName: person.displayName,
      avatarAsset: person.avatarAsset,
      caption: caption ?? '',
      posterAsset: posterAsset ?? '',
      durationMs: duration.inMilliseconds.clamp(3000, 20000),
      likes: 0,
      comments: 0,
      reposts: 0,
      shares: 0,
      createdAt: sampleNow,
      lookPostId: look?.id,
      audioLabel: 'Original audio · ${person.displayName}',
    );
    _reels.add(reel);
    return reel;
  }

  @override
  Future<void> delete(String id) async =>
      _reels.removeWhere((r) => r.id == id && r.designer == viewer);

  @override
  Future<PagedPage<Reel>> viewsPage(String username, {String? cursor}) async =>
      pageOfList(
        _sorted.where((r) => r.designer == username).toList(),
        cursor,
      );
}
