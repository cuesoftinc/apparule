import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

/// The real hardware camera behind the C6 viewfinder — `camera` plugin
/// (CameraX / AVFoundation). The caller picks the lens; the preview of the
/// front lens is mirrored by the plugin like a mirror, and no photo is ever
/// mirrored or turned by this class: the plugin hands back an upright frame.
class CameraServiceLive implements CameraService, VideoCamera {
  CameraController? _controller;
  List<CameraDescription> _cameras = const <CameraDescription>[];
  CameraFacing _facing = CameraFacing.front;
  bool _audio = false;
  final Stopwatch _recording = Stopwatch();

  @override
  bool get isReady => _controller?.value.isInitialized ?? false;

  @override
  CameraFacing get facing => _facing;

  @override
  bool get canFlip =>
      isReady &&
      _lens(CameraFacing.back) != null &&
      _lens(CameraFacing.front) != null;

  CameraDescription? _lens(CameraFacing facing) {
    final wanted = facing == CameraFacing.back
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    for (final camera in _cameras) {
      if (camera.lensDirection == wanted) return camera;
    }
    return null;
  }

  @override
  Future<void> initialize({
    bool audio = false,
    CameraFacing facing = CameraFacing.front,
  }) async {
    if (isReady) return;
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw const CameraPermissionDeniedException();
      final camera = _lens(facing) ?? _lens(facing.other) ?? _cameras.first;
      _facing = camera.lensDirection == CameraLensDirection.back
          ? CameraFacing.back
          : CameraFacing.front;
      _audio = audio;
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

  @override
  Future<CameraFacing> flip() async {
    final target = _lens(_facing.other);
    final previous = _controller;
    if (target == null || previous == null) return _facing;
    _controller = null;
    await previous.dispose();
    try {
      _controller = await _open(target, audio: _audio);
      _facing = _facing.other;
    } on CameraException {
      _controller = await _open(_lens(_facing)!, audio: _audio);
    }
    return _facing;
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
    return CameraPreview(controller);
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
