import 'dart:io';

import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/measurements/data/camera_service_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('capture-files'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('each pose reads its own file and deletes it once taken', () async {
    File('${directory.path}/front.jpg').writeAsBytesSync(<int>[1, 2, 3]);
    File('${directory.path}/side.jpg').writeAsBytesSync(<int>[4, 5]);
    final camera = CameraServiceFiles(directory: directory.path);

    await camera.initialize();
    expect(camera.isReady, isTrue);

    final front = await camera.takePhoto();
    expect(front.bytes, <int>[1, 2, 3]);
    expect(File('${directory.path}/front.jpg').existsSync(), isFalse);
    expect(File('${directory.path}/side.jpg').existsSync(), isTrue);

    final side = await camera.takePhoto(pose: CapturePose.side);
    expect(side.bytes, <int>[4, 5]);
    expect(File('${directory.path}/side.jpg').existsSync(), isFalse);
  });

  test('a pose without a file fails the capture', () async {
    final camera = CameraServiceFiles(directory: directory.path);

    await expectLater(camera.takePhoto(), throwsA(isA<FileSystemException>()));
  });
}
