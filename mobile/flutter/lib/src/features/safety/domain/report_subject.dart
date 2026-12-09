import 'package:flutter/foundation.dart';

/// What a report is about (D81).
enum ReportSubjectKind {
  post,
  comment,
  reel,
  story,
  live,

  /// One comment in a live stream's chat; it goes out as subject `live` with
  /// the id `live_comment:{id}` (flows/trust-safety.md §5).
  liveComment,
  event,
  message,
  conversation,
  account,
  ad,

  /// A shopper's review of an order (R48).
  review,
}

/// One reportable thing: its kind and id (a username for an account).
@immutable
class ReportSubject {
  const ReportSubject(this.kind, this.id);

  final ReportSubjectKind kind;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is ReportSubject && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// One account the viewer blocked, newest first in the Blocked Accounts list.
@immutable
class BlockedAccount {
  const BlockedAccount({
    required this.username,
    required this.displayName,
    required this.blockedAt,
    this.avatarUrl,
  });

  final String username;
  final String displayName;
  final DateTime blockedAt;

  /// The served avatar; the initials Avatar when null.
  final String? avatarUrl;
}

/// A restriction on an account: it may not start conversations or send to
/// non-followers (D86).
@immutable
class MessagingRestriction {
  const MessagingRestriction({required this.until});

  final DateTime until;
}

/// An own item held back for a person to check (Under Review): what it is,
/// when it went up and how far the check has got.
@immutable
class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.title,
    required this.postedAt,
    this.imageUrl,
    this.story = false,
    this.step = 2,
    this.steps = 4,
  });

  final String id;
  final String title;
  final DateTime postedAt;

  /// A picture of the item; a plain ground when null.
  final String? imageUrl;

  /// A story rather than a post.
  final bool story;

  /// The 1-based stage of the check, of [steps].
  final int step;
  final int steps;
}
