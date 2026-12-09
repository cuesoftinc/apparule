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
