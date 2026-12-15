import 'dart:async';

import 'package:apparule/src/core/data/persistence_service.dart';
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
    required this._service,
    required this._devices,
    required this._platform,
    this._readDeclined,
    this._writeDeclined,
    this.retryDelays = const <Duration>[
      Duration(seconds: 5),
      Duration(seconds: 30),
      Duration(minutes: 2),
    ],
  });

  final PushService _service;

  /// Whether the person said no to the prompt, kept across launches; held
  /// for the run only when none is given.
  final Future<bool> Function()? _readDeclined;
  final Future<void> Function()? _writeDeclined;
  bool _declined = false;
  final DeviceRepository _devices;
  final String Function() _platform;
  final List<Duration> retryDelays;
  String? _registered;
  String? _registering;
  Future<void>? _registration;
  Timer? _retry;

  /// The token the account holds for this phone, if any.
  String? get registeredToken => _registered;

  /// After sign-in: permission, then the token. A person who said no to the
  /// prompt is not asked again at launch.
  Future<void> start() async {
    if (!_service.isAvailable) return;
    try {
      if (!await _service.permissionGranted()) {
        if (_declined || (await _readDeclined?.call() ?? false)) return;
        if (!await _service.requestPermission()) {
          _declined = true;
          await _writeDeclined?.call();
          return;
        }
      }
      final token = await _service.token();
      if (token != null) await register(token);
    } on Object {
      // No token this time; the next launch asks again.
    }
  }

  /// Registers [token], unless the account already holds it or is being
  /// handed it now: iOS reports the launch's token as a refresh while the
  /// first registration is still on the wire (N250 sent it twice).
  Future<void> register(String token, {int attempt = 0}) {
    if (token == _registered) return Future<void>.value();
    if (token == _registering) return _registration!;
    _retry?.cancel();
    _registering = token;
    final registration = _register(token, attempt);
    _registration = registration;
    return registration;
  }

  Future<void> _register(String token, int attempt) async {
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
    } finally {
      if (_registering == token) {
        _registering = null;
        _registration = null;
      }
    }
  }

  /// Before sign-out, while the session still speaks for the account: the
  /// account drops this phone's token, then the platform does.
  Future<void> forget() async {
    _retry?.cancel();
    final token = _registered;
    _registered = null;
    _registering = null;
    _registration = null;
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
    readDeclined: ref.watch(persistenceServiceProvider).readPushDeclined,
    writeDeclined: ref.watch(persistenceServiceProvider).writePushDeclined,
  ),
);

String _platformName() =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
