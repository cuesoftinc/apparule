import 'dart:async';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/capture_sample_catalog.dart';
import 'package:apparule/src/features/measurements/data/light_meter.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The §10 TEST_MODE camera: previews and captures the bundled sample
/// frames — a front and a side photograph of the model of [body], each framed
/// so the capture guide traced from that model outlines it —
/// so simulators, CI, and the dev flavor run the full two-pose C6 journey
/// without hardware. [frontSampleId]/[sideSampleId] select which QC
/// scenario each pose's captured photo carries (`capture_samples.json`);
/// the capture screen's dev-flavor selector swaps them per pose, and
/// `MeasurementRepositoryFake` runs the real per-pose capture-qc.md
/// tables over each scenario's metrics.
class CameraServiceFake implements CameraService, VideoCamera, LightMeter {
  CameraServiceFake({
    this.frontSampleId = 'pass_frontal',
    this.sideSampleId = 'pass_side',
    this.permissionDenied = false,
    this.singleCamera = false,
    this.awaitsFirstReading = false,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  /// Whose photographs the camera serves: the signed-in person's body choice
  /// (the capture screen sets it), so they match the guide's silhouette.
  BodyChoice body = BodyChoice.neutral;

  String _asset(CapturePose pose) {
    final suffix = switch (body) {
      BodyChoice.women => '',
      BodyChoice.men => '_men',
      BodyChoice.neutral => '_neutral',
    };
    final view = pose == CapturePose.front ? 'frontal' : 'side';
    return 'assets/seed/dev/sample_$view$suffix.png';
  }

  final AssetBundle _bundle;

  final StreamController<double> _light = StreamController<double>.broadcast();

  /// Reports a mean luma (0 to 255) to the light meter, as a frame would.
  void shineLight(double luma) => _light.add(luma);

  /// A camera that has delivered no frame yet (a test shines the first).
  @override
  final bool awaitsFirstReading;

  /// No frames are read: the sample world is always well lit until a test
  /// shines a level.
  @override
  Stream<double> get lightLevels => _light.stream;

  /// The selected QC scenario per pose (see [CaptureSampleCatalog]).
  String frontSampleId;
  String sideSampleId;

  /// Simulates a denied CAMERA permission — [initialize] throws, driving
  /// the permission-denied EmptyState path in tests.
  final bool permissionDenied;

  /// Simulates a device with one lens: [canFlip] is false.
  final bool singleCamera;

  bool _ready = false;
  CameraFacing _facing = CameraFacing.front;

  @override
  CameraFacing get facing => _facing;

  @override
  bool get canFlip => _ready && !singleCamera;

  @override
  Future<CameraFacing> flip() async {
    if (canFlip) _facing = _facing.other;
    return _facing;
  }

  @override
  bool get isReady => _ready;

  @override
  Future<void> initialize({
    bool audio = false,
    CameraFacing facing = CameraFacing.front,
    Object? owner,
  }) async {
    _owner = owner;
    if (permissionDenied) throw const CameraPermissionDeniedException();
    _facing = singleCamera ? CameraFacing.back : facing;
    _ready = true;
  }

  Object? _owner;

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) {
    final image = Image.asset(_asset(pose), bundle: _bundle, fit: BoxFit.cover);
    // The front lens previews like a mirror, as the plugin's does; the back
    // lens and every captured photo are never mirrored.
    return _facing == CameraFacing.front
        ? Transform.flip(flipX: true, child: image)
        : image;
  }

  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) async {
    final front = pose == CapturePose.front;
    final data = await _bundle.load(_asset(pose));
    return CapturePhoto(
      bytes: data.buffer.asUint8List(),
      sampleId: front ? frontSampleId : sideSampleId,
    );
  }

  final Stopwatch _recording = Stopwatch();

  /// The sample world has no clip to record: the clip is the bundled sample
  /// still, which the fake repositories accept as a clip.
  @override
  Future<void> startVideo() async => _recording
    ..reset()
    ..start();

  @override
  Future<RecordedClip> stopVideo() async {
    _recording.stop();
    return RecordedClip(
      path: '/social/looks/adaora-lace-aso-ebi.jpg',
      duration: _recording.elapsed,
    );
  }

  @override
  Future<void> release({Object? owner}) async {
    // A screen replaced by another lets go after the new one asked.
    if (owner != null && _owner != null && !identical(owner, _owner)) return;
    _owner = null;
    _ready = false;
  }
}
