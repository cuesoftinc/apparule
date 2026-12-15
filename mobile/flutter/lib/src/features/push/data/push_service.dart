import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One push message: the string data the API sends with it (`kind`,
/// `notification_id`, and `ref_kind` and `ref_id` when it names a record).
class PushMessage {
  const PushMessage(this.data);

  final Map<String, String> data;

  String? get kind => data['kind'];
}

/// The push seam (mobile-implementation.md §3 services): permission, the
/// device token and the messages that reach the app. `PushServiceFirebase`
/// is the real one, `PushServiceFake` serves dev and CI, `PushServiceOff`
/// stands in where a build has no Firebase project.
abstract class PushService {
  /// Whether this build can receive push at all.
  bool get isAvailable;

  /// Whether notifications are already allowed, without asking.
  Future<bool> permissionGranted();

  /// Asks the system for permission to show notifications; true when granted.
  Future<bool> requestPermission();

  /// The device's token, or null when it has none yet (denied, or no APNs
  /// token on an iPhone).
  Future<String?> token();

  /// A new token, when the platform rotates it.
  Stream<String> get tokenRefreshes;

  /// A notification the person tapped while the app ran or was in the
  /// background.
  Stream<PushMessage> get opened;

  /// A message that arrived while the app was open.
  Stream<PushMessage> get received;

  /// The notification whose tap started the app from closed, once.
  Future<PushMessage?> initialMessage();

  /// Drops this device's token, so nothing more is sent to it.
  Future<void> forgetToken();
}

/// No push: a build with no Firebase project, or a platform without one.
class PushServiceOff implements PushService {
  const PushServiceOff();

  @override
  bool get isAvailable => false;

  @override
  Future<bool> permissionGranted() async => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream<String>.empty();

  @override
  Stream<PushMessage> get opened => const Stream<PushMessage>.empty();

  @override
  Stream<PushMessage> get received => const Stream<PushMessage>.empty();

  @override
  Future<PushMessage?> initialMessage() async => null;

  @override
  Future<void> forgetToken() async {}
}

/// The push service; off until di.dart swaps one in.
final Provider<PushService> pushServiceProvider = Provider<PushService>(
  (ref) => const PushServiceOff(),
);
