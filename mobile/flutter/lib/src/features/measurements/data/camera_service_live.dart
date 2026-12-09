import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

/// The real hardware camera behind the C6 viewfinder — `camera` plugin
/// (CameraX / AVFoundation), front lens preferred (the §10 flow stands
/// the subject facing their propped-up phone, legacy guide copy).
class CameraServiceLive implements CameraService, VideoCamera {
  CameraController? _controller;
  final Stopwatch _recording = Stopwatch();

  @override
  bool get isReady => _controller?.value.isInitialized ?? false;

  @override
  Future<void> initialize({bool audio = false}) async {
    if (isReady) return;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw const CameraPermissionDeniedException();
      final camera = cameras.firstWhere(
        (description) => description.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _controller = await _open(camera, audio: audio);
    } on CameraException catch (error) {
      // Both plugin spellings of a permission denial map to the one
      // domain exception the screen handles.
      if (error.code == 'CameraAccessDenied' ||
          error.code == 'CameraAccessDeniedWithoutPrompt' ||
          error.code == 'cameraPermission') {
        throw const CameraPermissionDeniedException();
      }
      rethrow;
    }
  }

  /// A microphone the person declined costs the sound, never the camera:
  /// the recording is silent and the upload carries no audio.
  Future<CameraController> _open(
    CameraDescription camera, {
    required bool audio,
  }) async {
    final controller = CameraController(
      camera,
      // High keeps the short edge ≥ 720px — comfortably above the QC
      // resolution floor (capture-qc.md §1) without max-res payloads;
      // the upload step's ≤2048px client resize (flows/vault.md §1)
      // joins with the API wave.
      ResolutionPreset.high,
      enableAudio: audio,
    );
    try {
      await controller.initialize();
      return controller;
    } on CameraException catch (error) {
      if (audio && error.code.startsWith('Audio')) {
        await controller.dispose();
        return _open(camera, audio: false);
      }
      await controller.dispose();
      rethrow;
    }
  }

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) {
    // One lens sees both poses — the pose axis matters to the fake only.
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    // The sensor's own shape fills the box by cover, never squashed or
    // stretched to a box of another shape; the guide sits on the same frame
    // the photo records.
    return Builder(
      builder: (context) {
        final sensor = controller.value.aspectRatio;
        final upright =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        final shown = upright ? 1 / sensor : sensor;
        return ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: 1000 * shown,
                height: 1000,
                child: CameraPreview(controller),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) async {
    final controller = _controller;
    if (controller == null) {
      throw StateError('takePhoto() before initialize()');
    }
    final file = await controller.takePicture();
    return CapturePhoto(bytes: await file.readAsBytes());
  }

  @override
  Future<void> startVideo() async {
    final controller = _controller;
    if (controller == null) {
      throw StateError('startVideo() before initialize()');
    }
    await controller.startVideoRecording();
    _recording
      ..reset()
      ..start();
  }

  @override
  Future<RecordedClip> stopVideo() async {
    final controller = _controller;
    if (controller == null) throw StateError('stopVideo() before initialize()');
    final file = await controller.stopVideoRecording();
    _recording.stop();
    return RecordedClip(path: file.path, duration: _recording.elapsed);
  }

  @override
  Future<void> release() async {
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
  }
}
