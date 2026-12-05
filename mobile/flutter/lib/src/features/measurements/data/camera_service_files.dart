import 'dart:io';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:flutter/widgets.dart';

/// Dev seam for proving the capture flow on a phone without a person in
/// front of it: the viewfinder, the permission prompt and the 3-2-1 stay the
/// real camera's, and the frame each pose takes is read from a file
/// (`front.jpg`, `side.jpg`) in the app's own storage instead of the lens,
/// and a frame is deleted once it is read.
/// Built only when the app is compiled with `CAPTURE_PHOTOS=files`.
class CameraServiceFiles implements CameraService {
  CameraServiceFiles({required CameraService camera, String? directory})
    : _camera = camera,
      _directory = directory ?? defaultDirectory();

  final CameraService _camera;
  final String _directory;

  /// iOS keeps the app container's Documents under `$HOME`; Android reads
  /// the app's external files folder.
  static String defaultDirectory() {
    if (Platform.isAndroid) {
      return '/storage/emulated/0/Android/data/io.cuesoft.apparule.dev/files';
    }
    return '${Platform.environment['HOME']}/Documents/capture-proof';
  }

  @override
  bool get isReady => _camera.isReady;

  @override
  Future<void> initialize() => _camera.initialize();

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) =>
      _camera.buildPreview(pose: pose);

  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) async {
    final file = File('$_directory/${pose.wireName}.jpg');
    final bytes = await file.readAsBytes();
    await file.delete();
    return CapturePhoto(bytes: bytes);
  }

  @override
  Future<void> release() => _camera.release();
}
