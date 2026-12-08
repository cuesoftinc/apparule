import 'dart:async';

import 'package:apparule/src/core/data/push_notification_service.dart';

/// No-op / controllable fake [PushNotificationService] for the dev flavor and
/// automated tests (F4-8 / #320).
class PushNotificationServiceFake implements PushNotificationService {
  PushNotificationServiceFake({
    this.token,
    this.platform = 'android',
    this.initialMessage,
  });

  final String? token;

  @override
  final String platform;

  final PushMessage? initialMessage;

  final StreamController<String> _tokenRefresh =
      StreamController<String>.broadcast();
  final StreamController<PushMessage> _opened =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> _foreground =
      StreamController<PushMessage>.broadcast();

  @override
  Future<String?> requestPermissionAndGetToken() async => token;

  @override
  Stream<String> get onTokenRefresh => _tokenRefresh.stream;

  @override
  Future<PushMessage?> getInitialMessage() async => initialMessage;

  @override
  Stream<PushMessage> get onMessageOpenedApp => _opened.stream;

  @override
  Stream<PushMessage> get onMessage => _foreground.stream;

  /// Test helper: simulate a token rotation from FCM.
  void emitTokenRefresh(String newToken) => _tokenRefresh.add(newToken);

  /// Test helper: simulate the user tapping a background push.
  void emitMessageOpenedApp(PushMessage message) => _opened.add(message);

  /// Test helper: simulate a foreground or silent capture push.
  void emitMessage(PushMessage message) => _foreground.add(message);

  Future<void> dispose() async {
    await _tokenRefresh.close();
    await _opened.close();
    await _foreground.close();
  }
}
