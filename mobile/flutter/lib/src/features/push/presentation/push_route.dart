import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notification_route.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:go_router/go_router.dart';

/// Kinds whose destination needs no record id.
const Set<NotificationKind> _withoutRef = <NotificationKind>{
  NotificationKind.payout,
  NotificationKind.payoutReady,
  NotificationKind.reportUpdate,
  NotificationKind.measurementShareRequest,
  NotificationKind.measurementShareRevoked,
  NotificationKind.parentConsentApproved,
  NotificationKind.parentConsentDeclined,
  NotificationKind.parentConsentExpired,
};

/// Where a tapped push goes, by the data the API sends with it (`kind`,
/// `ref_id`): an order push opens C8, a payout push C14, and the rest follow
/// the activity sheet's own mapping. A push that names no record (the "N new
/// likes" summary, a follower) or a kind this build does not know opens the
/// activity sheet. Null for a silent push, which has no destination.
GoRouteData? pushRoute(Map<String, String> data) {
  final wire = data['kind'];
  if (wire == 'capture_result') return null;
  final kind = NotificationKind.values
      .where((kind) => kind.wireName == wire)
      .firstOrNull;
  if (kind == null) return const NotificationsRoute();
  final ref = data['ref_id'] ?? '';
  // The push carries no actor, and a follower's route is the actor's profile.
  if (kind == NotificationKind.follow ||
      (ref.isEmpty && !_withoutRef.contains(kind))) {
    return const NotificationsRoute();
  }
  return notificationRoute(
    AppNotification(
      id: data['notification_id'] ?? '',
      kind: kind,
      payloadRef: ref,
      text: '',
      actorUsername: '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    ),
  );
}
