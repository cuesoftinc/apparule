import 'package:flutter/foundation.dart';

/// What a report is about (D81).
enum ReportSubjectKind {
  post,
  comment,
  reel,
  story,
  live,
  event,
  message,
  conversation,
  account,
  ad,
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
