import 'dart:io';
import 'dart:typed_data';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_files.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:flutter/widgets.dart';

/// Dev seam for phone pictures of every story state: the state to draw is the
/// word in `story-state.txt` in the app's proof folder, read on each call, so
/// one build shows all of them. Built only when the app is compiled with
/// `SAMPLE_STORIES=file`.
String storyProofState() {
  try {
    return File(
      '${CameraServiceFiles.defaultDirectory()}/story-state.txt',
    ).readAsStringSync().trim();
  } on Object {
    return '';
  }
}

/// The route the app opens on, from `story-route.txt` beside the state word
/// (`SAMPLE_STORIES=file` only), so a picture needs no taps to get there.
String? storyProofRoute() {
  if (const String.fromEnvironment('SAMPLE_STORIES') != 'file') return null;
  try {
    final route = File(
      '${CameraServiceFiles.defaultDirectory()}/story-route.txt',
    ).readAsStringSync().trim();
    return route.isEmpty ? null : route;
  } on Object {
    return null;
  }
}

/// The sample camera with the capture states on demand: `camera-denied`,
/// `camera-failed` and `camera-starting` (never ready) come from the state
/// word, and `photo-bad` takes a photo no one can open.
class CameraServiceProof implements CameraService {
  final CameraServiceFake _fake = CameraServiceFake();

  @override
  bool get isReady => _fake.isReady;

  @override
  Future<void> initialize({bool audio = false}) async {
    switch (storyProofState()) {
      case 'camera-denied':
        throw const CameraPermissionDeniedException();
      case 'camera-failed':
        throw StateError('camera busy');
      case 'camera-starting':
        return Future<void>.delayed(const Duration(days: 1));
    }
    return _fake.initialize();
  }

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) =>
      _fake.buildPreview(pose: pose);

  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) async {
    if (storyProofState() == 'photo-bad') {
      return CapturePhoto(bytes: Uint8List.fromList(<int>[0, 1, 2]));
    }
    return _fake.takePhoto(pose: pose);
  }

  @override
  Future<void> release() => _fake.release();
}
