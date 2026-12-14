import 'dart:async';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/light_meter.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The camera did not open within [CameraServiceLive.startTimeout] of the
/// app being in front: the screen shows its failed state with Try Again
/// instead of an endless skeleton.
class CameraStartTimeoutException implements Exception {
  const CameraStartTimeoutException();
}

/// The real hardware camera behind the C6 viewfinder — `camera` plugin
/// (CameraX / AVFoundation). The caller picks the lens; the preview of the
/// front lens is mirrored by the plugin like a mirror, and no photo is ever
/// mirrored or turned by this class: the plugin hands back an upright frame.
///
/// One instance serves every camera screen (Story, Reel, measurement), so it
/// owns the camera's lifecycle rather than each screen:
///
/// * Opening, flipping and releasing run one at a time, in call order. A
///   screen replaced by another (Story to Reel) releases before the next one
///   opens, so the plugin's single native session is never torn down under
///   the new preview.
/// * The app going to the background (hidden or paused) closes the camera,
///   and coming back opens it again on the same lens, with the same sound,
///   as the plugin asks of its callers. An inactive app (a permission prompt
///   over it) keeps the camera, so the microphone prompt never kills the
///   camera it came from.
/// * Opening that hangs counts only while the app is in front: after
///   [startTimeout] of that it fails with [CameraStartTimeoutException].
/// * The camera belongs to the screen that asked last. A screen replaced by
///   another (Story to Reel) is disposed after the new one has asked, so its
///   release is ignored rather than closing the new screen's camera.
/// * Right after another camera closed, the plugin can list no camera or fail
///   to open one for a moment: the list is read again after a short wait,
///   and a failed open is tried once more, the previous controller disposed
///   first, before the screen hears of it.
class CameraServiceLive
    with WidgetsBindingObserver
    implements CameraService, VideoCamera, LightMeter {
  CameraServiceLive({
    Future<List<CameraDescription>> Function()? cameras,
    this.startTimeout = const Duration(seconds: 8),
    this.listWaits = defaultCameraListWaits,
    this.retryWait = const Duration(milliseconds: 400),
  }) : _listCameras = cameras ?? availableCameras;

  final Future<List<CameraDescription>> Function() _listCameras;

  /// How long the camera may take to open while the app is in front.
  final Duration startTimeout;

  /// The waits before reading the camera list again while it is empty or
  /// fails (see [waitForCameras]).
  final List<Duration> listWaits;

  /// The pause before the one silent second try of a failed open.
  final Duration retryWait;

  /// The screen the camera is open for: the last to ask.
  Object? _owner;

  /// The open controller; the preview rebuilds whenever it changes.
  final ValueNotifier<CameraController?> _live =
      ValueNotifier<CameraController?>(null);
  CameraController? get _controller => _live.value;

  late final StreamController<double> _light =
      StreamController<double>.broadcast(
        onListen: _startMeter,
        onCancel: _stopMeter,
      );
  bool _metering = false;
  int _lastSampleMs = 0;
  List<CameraDescription> _cameras = const <CameraDescription>[];
  CameraFacing _facing = CameraFacing.front;
  bool _audio = false;
  final Stopwatch _recording = Stopwatch();

  /// Every open, flip and release waits for the one before it.
  Future<void> _queue = Future<void>.value();

  /// A screen holds the camera (between its initialize and its release).
  bool _held = false;

  /// The camera was closed because the app went to the background.
  bool _suspended = false;
  bool _observing = false;
  AppLifecycleState? _lifecycle;

  /// Re-arms the open watchdog when the app comes to the front or leaves.
  VoidCallback? _onLifecycle;

  bool get _inFront {
    final state = _lifecycle ?? WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = _queue.then((_) => op());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _observe(bool on) {
    if (on == _observing) return;
    _observing = on;
    if (on) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _onLifecycle?.call();
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (_held && !_suspended) {
          _suspended = true;
          unawaited(_serial(_close));
        }
      case AppLifecycleState.resumed:
        if (_held && _suspended) {
          _suspended = false;
          unawaited(_serial(_reopen));
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  bool get awaitsFirstReading => true;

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
    Object? owner,
  }) {
    _owner = owner;
    _held = true;
    _suspended = false;
    _observe(true);
    return _serial(() async {
      // Open already, with the sound this screen asked for: nothing to do.
      if (isReady && _audio == audio) return;
      _audio = audio;
      try {
        await _openFresh(facing);
      } on CameraException catch (error) {
        // Both plugin spellings of a permission denial map to the one
        // domain exception the screen handles.
        if (cameraAccessDenied(error)) {
          throw const CameraPermissionDeniedException();
        }
        rethrow;
      }
    });
  }

  /// Opens the lens on [facing] (the other one when there is none), once
  /// more after [retryWait] when the first open fails. A refused permission
  /// and an open that hung for [startTimeout] reach the screen at once: one
  /// is final, the other has had its wait. Whatever controller is open goes
  /// first: the plugin keeps one native session.
  Future<void> _openFresh(CameraFacing facing) async {
    for (var attempt = 0; ; attempt++) {
      await _close();
      _cameras = await waitForCameras(_listCameras, waits: listWaits);
      final camera = _lens(facing) ?? _lens(facing.other) ?? _cameras.first;
      try {
        await _openOn(camera);
        return;
      } on CameraStartTimeoutException {
        rethrow;
      } on Object catch (error) {
        if (attempt > 0 ||
            (error is CameraException && cameraAccessDenied(error))) {
          rethrow;
        }
        await Future<void>.delayed(retryWait);
      }
    }
  }

  /// Opens [camera] as the live controller and restarts the light meter.
  Future<void> _openOn(CameraDescription camera) async {
    _live.value = await _open(camera, audio: _audio);
    _facing = camera.lensDirection == CameraLensDirection.back
        ? CameraFacing.back
        : CameraFacing.front;
    if (_light.hasListener) unawaited(_startMeter());
  }

  /// Back from the background: the same lens again, if a screen still
  /// holds the camera. A failure leaves the camera closed; the screen's
  /// next capture reports it.
  Future<void> _reopen() async {
    if (!_held || _suspended || isReady || _cameras.isEmpty) return;
    final camera = _lens(_facing) ?? _cameras.first;
    try {
      await _openOn(camera);
    } on Object {
      // The preview stays empty; taking a photo fails into the error state.
    }
  }

  @override
  Future<CameraFacing> flip() => _serial(() async {
    final target = _lens(_facing.other);
    final previous = _controller;
    if (target == null || previous == null) return _facing;
    _live.value = null;
    await previous.dispose();
    try {
      await _openOn(target);
    } on CameraException {
      await _openOn(_lens(_facing)!);
    }
    return _facing;
  });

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
      // The light meter reads the frames: BGRA on iOS, a Y plane elsewhere.
      imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    );
    final opening = controller.initialize();
    try {
      await _whileInFront(opening);
      return controller;
    } on CameraStartTimeoutException {
      // The plugin cannot cancel an open; the stuck controller is disposed
      // once it settles, after whatever opens next.
      unawaited(_disposeWhenSettled(controller, opening));
      rethrow;
    } on CameraException catch (error) {
      await controller.dispose();
      if (audio && error.code.startsWith('Audio')) {
        return _open(camera, audio: false);
      }
      rethrow;
    }
  }

  /// [work], failing with [CameraStartTimeoutException] once it has run
  /// [startTimeout] while the app is in front. Time behind a system prompt
  /// or in the background does not count.
  Future<T> _whileInFront<T>(Future<T> work) {
    final done = Completer<T>();
    Timer? timer;
    void arm() {
      timer?.cancel();
      timer = null;
      if (_inFront && !done.isCompleted) {
        timer = Timer(startTimeout, () {
          if (!done.isCompleted) {
            done.completeError(const CameraStartTimeoutException());
          }
        });
      }
    }

    _onLifecycle = arm;
    arm();
    unawaited(
      work.then(
        (value) {
          if (!done.isCompleted) done.complete(value);
        },
        onError: (Object error, StackTrace stack) {
          if (!done.isCompleted) done.completeError(error, stack);
        },
      ),
    );
    return done.future.whenComplete(() {
      timer?.cancel();
      if (_onLifecycle == arm) _onLifecycle = null;
    });
  }

  /// Disposes a controller whose open timed out once the open settles. The
  /// plugin keeps one native session, so disposing it closes the live
  /// camera too: that one is opened again.
  Future<void> _disposeWhenSettled(
    CameraController stuck,
    Future<void> opening,
  ) async {
    try {
      await opening;
    } on Object {
      // Settled either way.
    }
    await _serial(() async {
      final live = _controller;
      await stuck.dispose();
      if (live != null) {
        _live.value = null;
        await live.dispose();
        await _reopen();
      }
    });
  }

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) {
    // One lens sees both poses — the pose axis matters to the fake only.
    // The preview follows the live controller, so a camera opened again
    // after the background shows without the screen rebuilding.
    return ValueListenableBuilder<CameraController?>(
      valueListenable: _live,
      builder: (context, controller, _) =>
          controller == null || !controller.value.isInitialized
          ? const SizedBox.shrink()
          : CameraPreview(controller),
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
  Stream<double> get lightLevels => _light.stream;

  Future<void> _startMeter() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isStreamingImages) {
      return;
    }
    _metering = true;
    try {
      await controller.startImageStream(_sample);
    } on CameraException {
      _metering = false;
    }
  }

  Future<void> _stopMeter() async {
    final controller = _controller;
    if (!_metering ||
        controller == null ||
        !controller.value.isStreamingImages) {
      return;
    }
    _metering = false;
    try {
      await controller.stopImageStream();
    } on CameraException {
      // The controller is going away.
    }
  }

  /// About four samples a second; the rest of the frames are dropped.
  void _sample(CameraImage image) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSampleMs < 250 || image.planes.isEmpty) return;
    _lastSampleMs = now;
    final plane = image.planes.first;
    final bgra = image.format.group == ImageFormatGroup.bgra8888;
    _light.add(
      estimateLuma(
        bytes: plane.bytes,
        width: image.width,
        height: image.height,
        rowStride: plane.bytesPerRow,
        pixelStride: bgra ? (plane.bytesPerPixel ?? 4) : 1,
        bgra: bgra,
      ),
    );
  }

  @override
  Future<void> release({Object? owner}) {
    // A screen replaced by another lets go after the new one asked: the
    // camera is the new screen's now.
    if (owner != null && _owner != null && !identical(owner, _owner)) {
      return Future<void>.value();
    }
    _owner = null;
    _held = false;
    _suspended = false;
    _observe(false);
    return _serial(_close);
  }

  Future<void> _close() async {
    final controller = _controller;
    _live.value = null;
    _metering = false;
    _recording.stop();
    await controller?.dispose();
  }
}

/// How long [waitForCameras] waits before each new read of the camera list.
const List<Duration> defaultCameraListWaits = <Duration>[
  Duration(milliseconds: 250),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
];

/// Whether [error] is the plugin refusing camera access, in any of its
/// spellings.
bool cameraAccessDenied(CameraException error) => switch (error.code) {
  'CameraAccessDenied' ||
  'CameraAccessDeniedWithoutPrompt' ||
  'CameraAccessRestricted' ||
  'cameraPermission' => true,
  _ => false,
};

/// The device's cameras from [list], read again after each of [waits] while
/// the list is empty or the read fails: right after a camera closes, CameraX
/// can report none for a moment. A refused permission is thrown at once; a
/// list still empty after the waits throws a `noCamera` [CameraException].
Future<List<CameraDescription>> waitForCameras(
  Future<List<CameraDescription>> Function() list, {
  List<Duration> waits = defaultCameraListWaits,
}) async {
  CameraException? failure;
  for (var attempt = 0; attempt <= waits.length; attempt++) {
    if (attempt > 0) await Future<void>.delayed(waits[attempt - 1]);
    try {
      final cameras = await list();
      if (cameras.isNotEmpty) return cameras;
      failure = null;
    } on CameraException catch (error) {
      if (cameraAccessDenied(error)) rethrow;
      failure = error;
    }
  }
  throw failure ?? CameraException('noCamera', 'No camera was found.');
}
