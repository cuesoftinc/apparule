import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'camera_service.g.dart';

/// The user declined (or previously revoked) camera access — C6 renders
/// the camera-permission EmptyState (explainer + settings deep-link +
/// "enter manually instead", flows/vault.md §1 edge cases).
class CameraPermissionDeniedException implements Exception {
  const CameraPermissionDeniedException();
}

/// Which lens the camera uses: the back one lets a friend take the photo,
/// the front one lets the person take it themselves.
enum CameraFacing {
  back,
  front;

  CameraFacing get other => this == back ? front : back;
}

/// Stateless-contract camera seam (mobile-implementation.md §3 services):
/// the C6 screen previews and captures through this interface only.
/// `CameraServiceLive` wraps the `camera` plugin (real hardware);
/// `CameraServiceFake` serves the bundled sample frame so simulators, CI,
/// and the dev flavor complete the full capture journey without a camera
/// (§10 TEST_MODE seam).
///
/// The preview is inherently a widget, so this seam — unlike the
/// repositories — exposes one build method; it stays presentation-free
/// otherwise.
abstract class CameraService {
  /// Acquires the camera on [facing] (the other lens when the device has
  /// only one). Throws [CameraPermissionDeniedException] when access is
  /// denied.
  ///
  /// [audio] also opens the microphone, for a recording that keeps the
  /// original sound (Reels and stories); measurement captures never do.
  ///
  /// [owner] is the screen asking (its State or view model): the camera is
  /// the newest owner's, so a screen replaced by another (Story to Reel),
  /// which lets go only after the new one asked, never closes it.
  Future<void> initialize({
    bool audio = false,
    CameraFacing facing = CameraFacing.front,
    Object? owner,
  });

  /// The lens in use.
  CameraFacing get facing;

  /// Whether the device has both a back and a front lens to switch between.
  bool get canFlip;

  /// Switches to the other lens and returns the one now in use.
  Future<CameraFacing> flip();

  /// Whether [initialize] completed and the preview/capture are usable.
  bool get isReady;

  /// The live viewfinder — fills the CaptureOverlay's 9:16 viewport
  /// slot. [pose] is the two-pose flow's current pose (M-10): hardware
  /// ignores it (one lens sees both poses); the fake serves its per-pose
  /// sample feed.
  Widget buildPreview({CapturePose pose = CapturePose.front});

  /// Captures one frame for [pose].
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front});

  /// Releases the camera (screen dispose). With [owner], only when that
  /// screen still holds it.
  Future<void> release({Object? owner});
}

/// A clip the camera recorded: the file on the device and how long it ran.
class RecordedClip {
  const RecordedClip({required this.path, required this.duration});

  final String path;
  final Duration duration;
}

/// A camera that can also record: story and Reel creators check for it.
abstract interface class VideoCamera {
  /// Starts recording; the preview keeps running.
  Future<void> startVideo();

  /// Stops recording and returns the clip.
  Future<RecordedClip> stopVideo();
}

extension CameraVideo on CameraService {
  /// This camera as a recorder, or null when it only takes photos.
  VideoCamera? get recorder {
    final camera = this;
    return camera is VideoCamera ? camera as VideoCamera : null;
  }
}

/// Overridden per entrypoint (di.dart): fakes carry `CameraServiceFake`;
/// prod swaps in `CameraServiceLive` (hardware is not env-gated the way
/// `*Remote` repositories are — the real viewfinder ships now, the real
/// pipeline with the API wave).
@Riverpod(keepAlive: true)
CameraService cameraService(Ref ref) => throw UnimplementedError(
  'cameraService must be overridden with a live or fake implementation '
  '(mobile-implementation.md §10 TEST_MODE seam)',
);
