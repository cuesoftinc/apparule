import 'dart:async';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:dio/dio.dart';

/// Coordinates FCM device token registration (`POST /api/v1/me/devices`),
/// sign-out deregistration (`DELETE /api/v1/me/devices/{token}`), deep-link
/// navigation (C8 orders, C14 payouts), and silent capture session refreshes
/// (F4-8 / #320).
class PushNotificationCoordinator {
  PushNotificationCoordinator({
    required Dio dio,
    required PushNotificationService pushService,
    required PersistenceService persistenceService,
    void Function(String location)? onNavigate,
    void Function(String? sessionId)? onCaptureRefresh,
    void Function(PushMessage message)? onForegroundNotification,
  }) : _dio = dio,
       _pushService = pushService,
       _persistenceService = persistenceService,
       _onNavigate = onNavigate,
       _onCaptureRefresh = onCaptureRefresh,
       _onForegroundNotification = onForegroundNotification;

  static const String _devicesPath = '/api/v1/me/devices';

  final Dio _dio;
  final PushNotificationService _pushService;
  final PersistenceService _persistenceService;
  final void Function(String location)? _onNavigate;
  final void Function(String? sessionId)? _onCaptureRefresh;
  final void Function(PushMessage message)? _onForegroundNotification;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<PushMessage>? _openedSub;
  StreamSubscription<PushMessage>? _foregroundSub;
  String? _registeredToken;
  bool _started = false;

  /// Starts push listeners, registers the current FCM token with
  /// `POST /api/v1/me/devices`, and handles any initial launch message.
  Future<void> startForSignedInUser() async {
    if (!_started) {
      _started = true;
      _tokenRefreshSub = _pushService.onTokenRefresh.listen((newToken) {
        unawaited(_handleTokenRefresh(newToken));
      });
      _openedSub = _pushService.onMessageOpenedApp.listen(handleOpenedMessage);
      _foregroundSub = _pushService.onMessage.listen(handleForegroundMessage);
    }

    await registerCurrentDevice();

    final initial = await _pushService.getInitialMessage();
    if (initial != null) {
      handleOpenedMessage(initial);
    }
  }

  /// Requests permission (best-effort) and registers the FCM device token via
  /// `POST /api/v1/me/devices`. Safe to call repeatedly.
  Future<String?> registerCurrentDevice() async {
    final token = await _pushService.requestPermissionAndGetToken();
    if (token == null || token.isEmpty) return null;
    await _registerToken(token);
    return token;
  }

  Future<void> _handleTokenRefresh(String newToken) async {
    if (newToken.isEmpty) return;
    final previous =
        _registeredToken ?? await _persistenceService.readPushToken();
    if (previous != null && previous.isNotEmpty && previous != newToken) {
      await _deleteTokenBestEffort(previous);
    }
    await _registerToken(newToken);
  }

  Future<void> _registerToken(String token) async {
    try {
      await _dio.post<void>(
        _devicesPath,
        data: <String, dynamic>{
          'token': token,
          'platform': _pushService.platform,
        },
      );
      _registeredToken = token;
      await _persistenceService.writePushToken(token);
    } on DioException {
      // Best-effort: device registration never blocks sign-in or browsing.
    }
  }

  /// Removes the registered device token from the backend via
  /// `DELETE /api/v1/me/devices/{token}` (called before sign-out clears the
  /// session Bearer token).
  Future<void> unregisterCurrentDevice() async {
    final token = _registeredToken ?? await _persistenceService.readPushToken();
    _registeredToken = null;
    await _persistenceService.clearPushToken();
    if (token == null || token.isEmpty) return;
    await _deleteTokenBestEffort(token);
  }

  Future<void> _deleteTokenBestEffort(String token) async {
    try {
      final encoded = Uri.encodeComponent(token);
      await _dio.delete<void>('$_devicesPath/$encoded');
    } on DioException {
      // Best-effort on sign-out / rotation.
    }
  }

  /// Handles a push tapped by the user (background or terminated launch).
  void handleOpenedMessage(PushMessage message) {
    if (message.isSilentCapture) {
      _onCaptureRefresh?.call(message.refId);
      return;
    }
    _onForegroundNotification?.call(message);
    final location = resolvePushRoute(message);
    if (location != null) {
      _onNavigate?.call(location);
    }
  }

  /// Handles a push received while the app is open (including silent
  /// `capture_result` pushes that refresh the active measurement session).
  void handleForegroundMessage(PushMessage message) {
    if (message.isSilentCapture) {
      _onCaptureRefresh?.call(message.refId);
      return;
    }
    _onForegroundNotification?.call(message);
  }

  Future<void> dispose() async {
    _started = false;
    await _tokenRefreshSub?.cancel();
    await _openedSub?.cancel();
    await _foregroundSub?.cancel();
    _tokenRefreshSub = null;
    _openedSub = null;
    _foregroundSub = null;
  }
}
