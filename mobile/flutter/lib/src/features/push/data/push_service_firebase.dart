import 'dart:async';

import 'package:apparule/src/features/push/data/push_config.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// The real push service: Firebase Cloud Messaging, started from the
/// flavor's public project values (no `google-services.json` or plist needed),
/// with APNs behind it on an iPhone.
class PushServiceFirebase implements PushService {
  PushServiceFirebase(this._config, {FirebaseMessaging? messaging})
    : _injected = messaging;

  final PushConfig _config;
  final FirebaseMessaging? _injected;
  Future<FirebaseMessaging>? _ready;

  static bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  bool get isAvailable =>
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android) &&
      _config.isCompleteFor(ios: _ios);

  Future<FirebaseMessaging> _messaging() => _ready ??= _start();

  Future<FirebaseMessaging> _start() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: _config.apiKeyFor(ios: _ios),
          appId: _config.appIdFor(ios: _ios),
          messagingSenderId: _config.senderId,
          projectId: _config.projectId,
        ),
      );
    }
    final messaging = _injected ?? FirebaseMessaging.instance;
    // A banner while the app is open, as the system shows one when it is not.
    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    return messaging;
  }

  static bool _allowed(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;

  @override
  Future<bool> permissionGranted() async =>
      _allowed(await (await _messaging()).getNotificationSettings());

  @override
  Future<bool> requestPermission() async =>
      _allowed(await (await _messaging()).requestPermission());

  @override
  Future<String?> token() async {
    final messaging = await _messaging();
    if (_ios) {
      // The APNs token arrives a moment after permission; Firebase refuses a
      // token before it.
      for (var attempt = 0; attempt < 5; attempt++) {
        if (await messaging.getAPNSToken() != null) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    try {
      // The API sends to FCM registration tokens, not installation ids.
      // ignore: deprecated_member_use
      return await messaging.getToken();
    } on FirebaseException {
      return null;
    }
  }

  @override
  Stream<String> get tokenRefreshes => Stream<FirebaseMessaging>.fromFuture(
    _messaging(),
    // The API sends to FCM registration tokens, not installation ids.
    // ignore: deprecated_member_use
  ).asyncExpand((messaging) => messaging.onTokenRefresh);

  @override
  Stream<PushMessage> get opened => Stream<FirebaseMessaging>.fromFuture(
    _messaging(),
  ).asyncExpand((_) => FirebaseMessaging.onMessageOpenedApp.map(_message));

  @override
  Stream<PushMessage> get received => Stream<FirebaseMessaging>.fromFuture(
    _messaging(),
  ).asyncExpand((_) => FirebaseMessaging.onMessage.map(_message));

  @override
  Future<PushMessage?> initialMessage() async {
    final message = await (await _messaging()).getInitialMessage();
    return message == null ? null : _message(message);
  }

  @override
  Future<void> forgetToken() async {
    // The API sends to FCM registration tokens, not installation ids.
    // ignore: deprecated_member_use
    await (await _messaging()).deleteToken();
  }

  static PushMessage _message(RemoteMessage message) =>
      PushMessage(<String, String>{
        for (final entry in message.data.entries) entry.key: '${entry.value}',
      });
}
