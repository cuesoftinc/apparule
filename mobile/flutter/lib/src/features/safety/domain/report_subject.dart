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
