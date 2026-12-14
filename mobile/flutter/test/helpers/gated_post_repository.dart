import 'dart:async';

import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/post.dart';

/// A post repository whose writes wait at a gate the test opens, and that
/// records what was sent: the slow network of an optimistic-action test.
class GatedPostRepository extends PostRepositoryFake {
  GatedPostRepository() : super(now: () => DateTime.utc(2026, 7, 22, 12));

  /// Every write, in the order the server received it.
  final List<String> sent = <String>[];

  Completer<void> _gate = Completer<void>();

  /// Writes complete as soon as they arrive.
  void open() {
    if (!_gate.isCompleted) _gate.complete();
  }

  /// Writes wait until [open].
  void close() {
    if (_gate.isCompleted) _gate = Completer<void>();
  }

  /// The next write fails after the gate opens.
  Object? failAfterGate;

  Future<void> _wait(String what) async {
    sent.add(what);
    await _gate.future;
    if (failAfterGate case final failure?) {
      failAfterGate = null;
      // ignore: only_throw_errors, the test arms any Exception or Error.
      throw failure;
    }
  }

  @override
  Future<Post> setLiked(String id, {required bool on}) async {
    await _wait('like:$on');
    return super.setLiked(id, on: on);
  }

  @override
  Future<Post> setSaved(String id, {required bool on}) async {
    await _wait('save:$on');
    return super.setSaved(id, on: on);
  }

  @override
  Future<void> setNotInterested(String id, {required bool on}) async {
    await _wait('not-interested:$on');
    return super.setNotInterested(id, on: on);
  }

  @override
  Future<Post> setReposted(String id, {required bool on}) async {
    await _wait('repost:$on');
    return super.setReposted(id, on: on);
  }

  @override
  Future<void> setFollow(String username, {required bool follow}) async {
    await _wait('follow:$username:$follow');
    return super.setFollow(username, follow: follow);
  }

  @override
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
    String? clientKey,
  }) async {
    await _wait('comment:$body');
    return super.addComment(
      postId,
      body,
      parentId: parentId,
      clientKey: clientKey,
    );
  }

  @override
  Future<PostComment> setCommentLiked(
    String commentId, {
    required bool on,
  }) async {
    await _wait('commentLike:$on');
    return super.setCommentLiked(commentId, on: on);
  }
}
