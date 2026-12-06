import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';

/// The TEST_MODE safety fake: in-memory sets.
class SafetyRepositoryFake with FailNextSeam implements SafetyRepository {
  SafetyRepositoryFake({this.restriction});

  /// A restriction to show the Messaging Restricted banner.
  final MessagingRestriction? restriction;

  final Set<String> _blocked = <String>{};

  /// The reports filed, in order.
  final List<({ReportSubject subject, ReportReason reason, String? detail})>
  filedReports =
      <({ReportSubject subject, ReportReason reason, String? detail})>[];

  @override
  Future<void> report(
    ReportSubject subject,
    ReportReason reason, {
    String? detail,
  }) async {
    maybeFailNext();
    filedReports.add((subject: subject, reason: reason, detail: detail));
  }

  @override
  Future<void> block(String username) async {
    maybeFailNext();
    _blocked.add(username);
  }

  @override
  Future<void> unblock(String username) async => _blocked.remove(username);

  @override
  Future<bool> isBlocked(String username) async => _blocked.contains(username);

  @override
  Future<MessagingRestriction?> restrictionFor(String username) async =>
      restriction;
}
