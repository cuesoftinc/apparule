import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';

/// The TEST_MODE safety fake: in-memory sets.
class SafetyRepositoryFake with FailNextSeam implements SafetyRepository {
  SafetyRepositoryFake({this.restriction});

  /// A restriction to show the Messaging Restricted banner.
  final MessagingRestriction? restriction;

  /// Blocked usernames and when, in the order they were blocked.
  final Map<String, DateTime> _blocked = <String, DateTime>{};

  /// The own items under review, by id.
  final Map<String, ReviewItem> reviewItems = <String, ReviewItem>{};

  /// How many times the viewer asked for a restriction review.
  int reviewRequests = 0;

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

  /// What each block was made from, in order, as the API's staff signal
  /// would name it.
  final List<({String username, ReportSubject? from})> blockSources =
      <({String username, ReportSubject? from})>[];

  @override
  Future<void> block(String username, {ReportSubject? from}) async {
    maybeFailNext();
    _blocked.putIfAbsent(username, DateTime.now);
    blockSources.add((username: username, from: from));
  }

  @override
  Future<void> unblock(String username) async {
    maybeFailNext();
    _blocked.remove(username);
  }

  @override
  Future<bool> isBlocked(String username) async =>
      _blocked.containsKey(username);

  @override
  Future<PagedPage<BlockedAccount>> blockedPage({String? cursor}) async {
    maybeFailNext();
    return pageOfList(<BlockedAccount>[
      for (final entry in _blocked.entries.toList().reversed)
        BlockedAccount(
          username: entry.key,
          displayName: entry.key,
          blockedAt: entry.value,
        ),
    ], cursor);
  }

  @override
  Future<MessagingRestriction?> restrictionFor(String username) async =>
      restriction;

  @override
  Future<List<ReviewItem>> underReview() async => reviewItems.values.toList();

  @override
  Future<ReviewItem> reviewItem(String id) async {
    maybeFailNext();
    final item = reviewItems[id];
    if (item == null) throw NoAccessError('not your item');
    return item;
  }

  @override
  Future<void> askForReview() async {
    maybeFailNext();
    reviewRequests++;
  }
}
