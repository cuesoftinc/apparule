import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Normalized FCM push message payload (api/commerce/notify/__init__.py).
///
/// The backend sends:
/// - `notification_id`: NOTIFICATION row id
/// - `kind`: `quote` | `status_change` | `payout` | `capture_result` |
///   `like` | `follow` | `comment`
/// - `ref_kind`: `request` | `post` | `session` | `account`
/// - `ref_id`: the target entity id (order id, post id, session id)
class PushMessage {
  const PushMessage({
    required this.kind,
    this.notificationId,
    this.refKind,
    this.refId,
    this.title,
    this.body,
  });

  factory PushMessage.fromData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    final kind = (data['kind'] as String? ?? '').trim();
    final notificationId = (data['notification_id'] as String?)?.trim();
    final refKind = (data['ref_kind'] as String?)?.trim();
    final refId = ((data['ref_id'] ?? data['payload_ref']) as String?)?.trim();
    return PushMessage(
      kind: kind,
      notificationId: notificationId != null && notificationId.isNotEmpty
          ? notificationId
          : null,
      refKind: refKind != null && refKind.isNotEmpty ? refKind : null,
      refId: refId != null && refId.isNotEmpty ? refId : null,
      title: title,
      body: body,
    );
  }

  final String kind;
  final String? notificationId;
  final String? refKind;
  final String? refId;
  final String? title;
  final String? body;

  /// Silent capture completion push (`api/commerce/notify/__init__.py` SILENT).
  bool get isSilentCapture => kind == 'capture_result' || refKind == 'session';

  /// Order notification (`quote`, `status_change`, or `ref_kind == 'request'`).
  bool get isOrder =>
      kind == 'quote' || kind == 'status_change' || refKind == 'request';

  /// Designer payout notification (`payout`).
  bool get isPayout => kind == 'payout';
}

/// Maps a tapped push notification to its in-app GoRouter location
/// (F4-8 / #320: order pushes → C8, payout pushes → C14, silent capture
/// pushes return null and refresh the session instead).
String? resolvePushRoute(PushMessage message) {
  if (message.isSilentCapture) return null;

  if (message.isPayout) {
    return const EarningsRoute().location;
  }

  if (message.isOrder) {
    final id = message.refId;
    if (id != null && id.isNotEmpty) {
      return OrderDetailRoute(id: id).location;
    }
    return const OrdersRoute().location;
  }

  if ((message.kind == 'like' || message.kind == 'comment') &&
      message.refKind == 'post') {
    final id = message.refId;
    if (id != null && id.isNotEmpty) {
      return PostDetailRoute(id: id).location;
    }
  }

  if (message.kind == 'follow' ||
      message.kind == 'like' ||
      message.kind == 'comment') {
    return const NotificationsRoute().location;
  }

  return null;
}

/// Abstract push notification seam (F4-8 / #320): `PushNotificationServiceFcm`
/// runs on prod; `PushNotificationServiceFake` runs on dev and tests.
abstract class PushNotificationService {
  /// Wire platform name expected by `POST /api/v1/me/devices`:
  /// `android` | `ios` | `web`.
  String get platform;

  /// Requests OS notification permission (best-effort) and returns the
  /// current FCM device token, or null if unavailable or denied.
  Future<String?> requestPermissionAndGetToken();

  /// Emits rotated FCM device tokens while the app is running.
  Stream<String> get onTokenRefresh;

  /// Returns the push notification that launched the app from terminated
  /// state, if any.
  Future<PushMessage?> getInitialMessage();

  /// Emits pushes tapped by the user while the app was backgrounded.
  Stream<PushMessage> get onMessageOpenedApp;

  /// Emits foreground messages and silent data pushes (e.g. `capture_result`).
  Stream<PushMessage> get onMessage;
}

/// Overridden per entrypoint in `di.dart`.
final Provider<PushNotificationService> pushNotificationServiceProvider =
    Provider<PushNotificationService>(
      (ref) => throw UnimplementedError(
        'pushNotificationServiceProvider must be overridden with a Fake '
        'or FCM implementation',
      ),
    );
