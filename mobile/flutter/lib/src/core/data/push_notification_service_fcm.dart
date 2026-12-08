import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Top-level FCM background handler (required by `firebase_messaging` for
/// silent background pushes when the app is paused/terminated).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    try {
      await Firebase.initializeApp();
    } on Object {
      // No native Firebase config present.
    }
  }
}

/// Real `firebase_messaging` implementation of [PushNotificationService]
/// wired for the prod flavor (F4-8 / #320).
///
/// Guards every SDK call behind `Firebase.apps.isNotEmpty` so local builds
/// without `flutterfire configure` still run cleanly instead of crashing.
class PushNotificationServiceFcm implements PushNotificationService {
  PushNotificationServiceFcm({FirebaseMessaging? messaging})
    : _messagingOverride = messaging;

  final FirebaseMessaging? _messagingOverride;

  FirebaseMessaging? get _messaging {
    if (_messagingOverride != null) return _messagingOverride;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseMessaging.instance;
  }

  @override
  String get platform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      _ => 'android',
    };
  }

  @override
  Future<String?> requestPermissionAndGetToken() async {
    final messaging = _messaging;
    if (messaging == null) return null;
    try {
      final settings = await messaging.requestPermission();
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!allowed) return null;
      final token = await messaging.getToken();
      if (token == null || token.isEmpty) return null;
      return token;
    } on Object {
      return null;
    }
  }

  @override
  Stream<String> get onTokenRefresh {
    final messaging = _messaging;
    if (messaging == null) return const Stream<String>.empty();
    return messaging.onTokenRefresh;
  }

  @override
  Future<PushMessage?> getInitialMessage() async {
    final messaging = _messaging;
    if (messaging == null) return null;
    try {
      final message = await messaging.getInitialMessage();
      if (message == null) return null;
      return _fromRemote(message);
    } on Object {
      return null;
    }
  }

  @override
  Stream<PushMessage> get onMessageOpenedApp {
    if (_messaging == null) return const Stream<PushMessage>.empty();
    return FirebaseMessaging.onMessageOpenedApp.map(_fromRemote);
  }

  @override
  Stream<PushMessage> get onMessage {
    if (_messaging == null) return const Stream<PushMessage>.empty();
    return FirebaseMessaging.onMessage.map(_fromRemote);
  }

  static PushMessage _fromRemote(RemoteMessage message) => PushMessage.fromData(
    message.data,
    title: message.notification?.title,
    body: message.notification?.body,
  );
}
