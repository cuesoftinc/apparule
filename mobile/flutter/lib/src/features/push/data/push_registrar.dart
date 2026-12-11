import 'dart:async';

import 'package:apparule/src/features/push/data/device_repository.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps this phone's token on the signed-in account: asks permission, hands
/// the token to `/me/devices`, follows a rotated token and drops it before
/// sign-out. Push is best effort: a failure here never reaches the person; a
/// registration the API refused is tried again after each of [retryDelays].
class PushRegistrar {
  PushRegistrar({
    required PushService service,
    required DeviceRepository devices,
    required String Function() platform,
    this.retryDelays = const <Duration>[
      Duration(seconds: 5),
      Duration(seconds: 30),
      Duration(minutes: 2),
    ],
  }) : _service = service,
       _devices = devices,
       _platform = platform;

  final PushService _service;
  final DeviceRepository _devices;
  final String Function() _platform;
  final List<Duration> retryDelays;
  String? _registered;
  Timer? _retry;

  /// The token the account holds for this phone, if any.
  String? get registeredToken => _registered;

  /// After sign-in: permission, then the token.
  Future<void> start() async {
    if (!_service.isAvailable) return;
    try {
      if (!await _service.requestPermission()) return;
      final token = await _service.token();
      if (token != null) await register(token);
    } on Object {
      // No token this time; the next launch asks again.
    }
  }

  /// Registers [token], unless the account already holds it.
  Future<void> register(String token, {int attempt = 0}) async {
    if (token == _registered) return;
    _retry?.cancel();
    try {
      await _devices.register(token, platform: _platform());
      _registered = token;
    } on Object catch (error) {
      debugPrint('push: device registration failed (${error.runtimeType})');
      if (attempt < retryDelays.length) {
        _retry = Timer(
          retryDelays[attempt],
          () => unawaited(register(token, attempt: attempt + 1)),
        );
      }
    }
  }

  /// Before sign-out, while the session still speaks for the account: the
  /// account drops this phone's token, then the platform does.
  Future<void> forget() async {
    _retry?.cancel();
    final token = _registered;
    _registered = null;
    if (token == null) return;
    try {
      await _devices.unregister(token).timeout(const Duration(seconds: 5));
      await _service.forgetToken();
    } on Object {
      // Sign-out never waits on the network.
    }
  }
}

final Provider<PushRegistrar> pushRegistrarProvider = Provider<PushRegistrar>(
  (ref) => PushRegistrar(
    service: ref.watch(pushServiceProvider),
    devices: ref.watch(deviceRepositoryProvider),
    platform: _platformName,
  ),
);

String _platformName() =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
