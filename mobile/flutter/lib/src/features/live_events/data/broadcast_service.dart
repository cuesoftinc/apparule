import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The host denied (or earlier revoked) camera or microphone access.
class BroadcastPermissionDeniedException implements Exception {
  const BroadcastPermissionDeniedException();
}

/// Where the host's encoder stands.
enum BroadcastState {
  /// Preview only; nothing is sent.
  idle,

  /// Reaching the media server.
  connecting,

  /// Sending to the media server.
  live,

  /// The link dropped and the encoder is trying again.
  reconnecting,

  /// The link could not be made or kept.
  failed,
}

/// Stateless-contract broadcast seam: the Go Live screens preview and publish
/// through this interface only. `BroadcastServiceHaishin` wraps the
/// HaishinKit plugin (the phone's camera and microphone over RTMP);
/// `BroadcastServiceFake` previews a sample frame and pretends to publish, so
/// simulators, CI and the dev flavor run the host flow without hardware.
abstract class BroadcastService {
  /// Asks for camera and microphone access and starts the preview. Throws
  /// [BroadcastPermissionDeniedException] when access is denied.
  Future<void> prepare();

  /// The camera picture, filling its parent.
  Widget buildPreview();

  /// Sends the camera and microphone to the RTMP [url]; [state] reports how
  /// it goes.
  Future<void> start(String url);

  /// Stops sending; the preview keeps running.
  Future<void> stop();

  Future<void> setMicrophone({required bool on});

  Future<void> setCamera({required bool on});

  /// Swaps the front and back cameras.
  Future<void> flip();

  Stream<BroadcastState> get state;

  /// Releases the camera and microphone.
  Future<void> release();
}

/// Overridden per entrypoint (di.dart): the dev flavor and tests carry
/// `BroadcastServiceFake`; the app swaps in the real encoder.
final broadcastServiceProvider = Provider<BroadcastService>(
  (ref) => throw UnimplementedError(
    'broadcastServiceProvider is overridden by fakeRepositoryOverrides',
  ),
);

/// The TEST_MODE broadcaster: previews the bundled sample frame and walks
/// idle, connecting and live on [start].
class BroadcastServiceFake implements BroadcastService {
  BroadcastServiceFake({
    this.permissionDenied = false,
    this.connectDelay = Duration.zero,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  static const String _asset = 'assets/seed/dev/sample_frontal.png';

  final bool permissionDenied;
  final Duration connectDelay;
  final AssetBundle _bundle;
  final StreamController<BroadcastState> _states =
      StreamController<BroadcastState>.broadcast();

  /// What the screens asked of the encoder, in order, for tests.
  final List<String> calls = <String>[];

  /// Reports a state as if the link had changed, for tests.
  void emit(BroadcastState value) => _states.add(value);

  @override
  Future<void> prepare() async {
    calls.add('prepare');
    if (permissionDenied) throw const BroadcastPermissionDeniedException();
  }

  @override
  Widget buildPreview() =>
      Image.asset(_asset, bundle: _bundle, fit: BoxFit.cover);

  @override
  Future<void> start(String url) async {
    calls.add('start $url');
    _states.add(BroadcastState.connecting);
    if (connectDelay > Duration.zero) await Future<void>.delayed(connectDelay);
    _states.add(BroadcastState.live);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _states.add(BroadcastState.idle);
  }

  @override
  Future<void> setMicrophone({required bool on}) async =>
      calls.add('microphone $on');

  @override
  Future<void> setCamera({required bool on}) async => calls.add('camera $on');

  @override
  Future<void> flip() async => calls.add('flip');

  @override
  Stream<BroadcastState> get state => _states.stream;

  @override
  Future<void> release() async {
    calls.add('release');
  }
}
