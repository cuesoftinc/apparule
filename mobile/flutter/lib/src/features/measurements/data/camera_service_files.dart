import 'dart:io';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:flutter/widgets.dart';

/// Dev seam for proving the capture flow on a phone without a person in
/// front of it and without asking for camera access: the viewfinder shows the
/// pose's frame and the shutter takes it, read from a file (`front.jpg`,
/// `side.jpg`) in the app's own storage; a frame is deleted once taken.
/// Built only when the app is compiled with `CAPTURE_PHOTOS=files`.
class CameraServiceFiles implements CameraService {
  CameraServiceFiles({String? directory})
    : _directory = directory ?? defaultDirectory();

  final String _directory;

  /// iOS keeps the app container's Documents under `$HOME`; Android reads
  /// the app's external files folder.
  static String defaultDirectory() {
    if (Platform.isAndroid) {
      return '/storage/emulated/0/Android/data/io.cuesoft.apparule.dev/files';
    }
    return '${Platform.environment['HOME']}/Documents/capture-proof';
  }

  File _file(CapturePose pose) => File('$_directory/${pose.wireName}.jpg');

  @override
  bool get isReady => true;

  @override
  Future<void> initialize() async {}

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) {
    final file = _file(pose);
    return Image.file(
      file,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
    );
  }

  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) async {
    final file = _file(pose);
    final bytes = await file.readAsBytes();
    await file.delete();
    return CapturePhoto(bytes: bytes);
  }

  @override
  Future<void> release() async {}
}
