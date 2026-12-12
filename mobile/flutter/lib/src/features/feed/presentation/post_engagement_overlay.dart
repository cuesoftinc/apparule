import 'dart:math' as math;

import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'post_engagement_overlay.g.dart';

/// The viewer's engagement toggles on a post.
enum EngagementKind { like, save, repost }

/// One toggle's local truth: [base] is what the server showed when the
/// viewer first tapped, [confirmed] the last value it accepted, [intent]
/// what the screen shows now.
@immutable
class EngagementToggle {
  const EngagementToggle({
    required this.base,
    required this.confirmed,
    required this.intent,
  });

  final bool base;
  final bool confirmed;
  final bool intent;

  EngagementToggle copyWith({bool? confirmed, bool? intent}) =>
      EngagementToggle(
        base: base,
        confirmed: confirmed ?? this.confirmed,
        intent: intent ?? this.intent,
      );
}

/// A post's local engagement: toggles plus comments added here.
@immutable
class PostEngagement {
  const PostEngagement({
    this.toggles = const <EngagementKind, EngagementToggle>{},
    this.commentsBase,
    this.commentsAdded = 0,
  });

  final Map<EngagementKind, EngagementToggle> toggles;
  final int? commentsBase;
  final int commentsAdded;

  /// [raw] as the viewer sees it. A toggle whose base no longer matches the
  /// server's value has been reconciled by a refetch and defers to it.
  Post applyTo(Post raw) {
    var post = raw;
    final like = toggles[EngagementKind.like];
    if (like != null && like.base == raw.liked) {
      post = post.copyWith(
        liked: like.intent,
        likeCount: _count(raw.likeCount, like),
      );
    }
    final save = toggles[EngagementKind.save];
    if (save != null && save.base == raw.saved) {
      post = post.copyWith(
        saved: save.intent,
        saveCount: _count(raw.saveCount, save),
      );
    }
    final repost = toggles[EngagementKind.repost];
    if (repost != null && repost.base == raw.reposted) {
      post = post.copyWith(
        reposted: repost.intent,
        repostCount: _count(raw.repostCount, repost),
      );
    }
    if (commentsAdded != 0 && commentsBase == raw.commentCount) {
      post = post.copyWith(
        commentCount: math.max(0, raw.commentCount + commentsAdded),
      );
    }
    return post;
  }

  static int _count(int raw, EngagementToggle t) =>
      math.max(0, raw + (t.intent ? 1 : 0) - (t.base ? 1 : 0));

  PostEngagement withToggle(EngagementKind kind, EngagementToggle toggle) =>
      PostEngagement(
        toggles: <EngagementKind, EngagementToggle>{...toggles, kind: toggle},
        commentsBase: commentsBase,
        commentsAdded: commentsAdded,
      );

  PostEngagement withComments({required int base, required int added}) =>
      PostEngagement(
        toggles: toggles,
        commentsBase: base,
        commentsAdded: added,
      );
}

/// The viewer's local view of every post they touched (`postId →
/// engagement`): a tap flips it THIS frame, every surface that draws the
/// post reads it, so counts agree on the feed, detail and grids until a
/// refetch brings the server's own values (which then win).
@Riverpod(keepAlive: true)
class PostEngagementOverlay extends _$PostEngagementOverlay {
  @override
  Map<String, PostEngagement> build() => const <String, PostEngagement>{};

  /// Flips [kind] on the post [raw] to [on] and returns the value the
  /// server last confirmed (what a failed send returns to).
  bool intend(Post raw, EngagementKind kind, {required bool on}) {
    final rawValue = _rawValue(raw, kind);
    final entry = state[raw.id] ?? const PostEngagement();
    final current = entry.toggles[kind];
    final live = current != null && current.base == rawValue;
    final toggle = live
        ? current.copyWith(intent: on)
        : EngagementToggle(base: rawValue, confirmed: rawValue, intent: on);
    state = <String, PostEngagement>{
      ...state,
      raw.id: entry.withToggle(kind, toggle),
    };
    return toggle.confirmed;
  }

  void confirm(String postId, EngagementKind kind, {required bool value}) =>
      _update(postId, kind, (t) => t.copyWith(confirmed: value));

  /// A failed send: the screen returns to `to`, the last confirmed value.
  void rollBack(String postId, EngagementKind kind, {required bool to}) =>
      _update(postId, kind, (t) => t.copyWith(intent: to));

  /// Notes the comment count [raw] shows, so comments added here are
  /// counted against it until a refetch brings the server's own count.
  void noteCommentBase(Post raw) {
    final entry = state[raw.id] ?? const PostEngagement();
    if (entry.commentsBase == raw.commentCount) return;
    state = <String, PostEngagement>{
      ...state,
      raw.id: entry.withComments(base: raw.commentCount, added: 0),
    };
  }

  /// The post gained [by] comments here (negative when one failed). Ignored
  /// until [noteCommentBase] has seen the post, which the refetch covers.
  void addComments(String postId, int by) {
    final entry = state[postId];
    final base = entry?.commentsBase;
    if (entry == null || base == null) return;
    state = <String, PostEngagement>{
      ...state,
      postId: entry.withComments(base: base, added: entry.commentsAdded + by),
    };
  }

  void _update(
    String postId,
    EngagementKind kind,
    EngagementToggle Function(EngagementToggle) change,
  ) {
    final entry = state[postId];
    final toggle = entry?.toggles[kind];
    if (entry == null || toggle == null) return;
    state = <String, PostEngagement>{
      ...state,
      postId: entry.withToggle(kind, change(toggle)),
    };
  }

  static bool _rawValue(Post raw, EngagementKind kind) => switch (kind) {
    EngagementKind.like => raw.liked,
    EngagementKind.save => raw.saved,
    EngagementKind.repost => raw.reposted,
  };
}

/// [post] with the viewer's local engagement applied.
Post withLocalEngagement(Post post, Map<String, PostEngagement> overlay) =>
    overlay[post.id]?.applyTo(post) ?? post;
