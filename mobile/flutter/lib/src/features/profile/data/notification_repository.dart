import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notification_repository.g.dart';

/// Abstract notification repository — C10 sits in the profile feature
/// (mobile-implementation.md §3: its entry point is the profile tab's
/// bell affordance / the C2 top-bar bell). Read state is a REAL mutation
/// that persists for the session (the web `/notifications/read` seam).
abstract class NotificationRepository {
  /// One page of the signed-in user's activity, newest first (SOC-008); the
  /// first when [cursor] is null.
  Future<PagedPage<AppNotification>> notificationsPage({String? cursor});

  /// Marks everything read — opening C10 clears the unread state the
  /// next visit renders (and the MI-16 Orders-tab badge).
  Future<void> markAllRead();

  /// Marks only the ORDER-kind rows read — visiting the Orders tab
  /// clears the MI-16 badge without touching social unreads (web
  /// `markOrderKindsRead` / DashboardShell parity).
  Future<void> markOrderKindsRead();

  /// C10 swipe-to-clear.
  Future<void> remove(String id);

  /// Every unread row, across all pages: the Home bell's dot and the MI-16
  /// Orders tab badge (its order-kind rows) both read this one answer.
  Future<List<AppNotification>> unread();
}

/// A repository whose last read could not load the order updates: the list
/// shows its other rows under the Figma `Banner Row`.
abstract interface class NotificationOrdersStatus {
  bool get orderUpdatesFailed;
}

/// A repository told each time the Notifications screen opens a read, apart
/// from the Home bell's own reads (the sample states step per visit).
abstract interface class NotificationVisits {
  void beginVisit();
}

/// Overridden per entrypoint (di.dart) — no default implementation exists
/// until the API wave lands `*Remote` (mobile-implementation.md §6).
@Riverpod(keepAlive: true)
NotificationRepository notificationRepository(Ref ref) =>
    throw UnimplementedError(
      'notificationRepository must be overridden with a *Fake or *Remote '
      'implementation (mobile-implementation.md §6)',
    );
