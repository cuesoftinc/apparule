import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// An image whose first frame arrives only when [complete] is called, so a
/// test can hold a picture slot in its loading state and then land it.
class PendingImage extends ImageProvider<PendingImage> {
  final Completer<ImageInfo> _info = Completer<ImageInfo>();

  /// Lands the picture: a 2 by 2 test image.
  Future<void> complete(WidgetTester tester) async {
    final image = await tester.runAsync<ui.Image>(
      () => createTestImage(width: 2, height: 2),
    );
    _info.complete(ImageInfo(image: image!));
  }

  @override
  Future<PendingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<PendingImage>(this);

  @override
  ImageStreamCompleter loadImage(
    PendingImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_info.future);
}
