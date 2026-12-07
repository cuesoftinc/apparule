import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Safety: reports, blocks and restrictions, for every area.
abstract class SafetyRepository {
  Future<void> report(
    ReportSubject subject,
    ReportReason reason, {
    String? detail,
  });

  Future<void> block(String username);

  Future<void> unblock(String username);

  Future<bool> isBlocked(String username);

  /// The viewer's messaging restriction, if one is active.
  Future<MessagingRestriction?> restrictionFor(String username);

  /// The own item [id] under review. Throws `NoAccessError` for an item that
  /// is not the viewer's.
  Future<ReviewItem> reviewItem(String id);

  /// Asks a person to look at the viewer's messaging restriction again.
  Future<void> askForReview();
}

/// Overridden per entrypoint (di.dart).
final safetyRepositoryProvider = Provider<SafetyRepository>(
  (ref) => throw UnimplementedError(
    'safetyRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
