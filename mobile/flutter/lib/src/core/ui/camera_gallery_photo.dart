import 'dart:async';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The newest photo for the gallery tile of a camera drawn with
/// `CameraChrome` (Story and Reel alike): give it to the chrome as
/// `galleryImage`. A camera screen calls [startLatestPhoto] in `initState`,
/// [stopLatestPhoto] in `dispose` and [loadLatestPhoto] once its camera
/// has opened (or failed) and whenever it returns to the viewfinder.
mixin CameraGalleryPhoto<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, WidgetsBindingObserver {
  Uint8List? _latestPhoto;
  ImageProvider<Object>? _galleryImage;
  bool _readingLatestPhoto = false;

  /// True while the camera is still opening, so its own prompt goes first.
  bool get cameraStarting;

  /// The picture for the tile; null keeps the image glyph.
  ImageProvider<Object>? get galleryImage => _galleryImage;

  void startLatestPhoto() => WidgetsBinding.instance.addObserver(this);

  void stopLatestPhoto() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera's own prompt resumes the app too; the first read waits.
    if (state == AppLifecycleState.resumed && !cameraStarting) {
      unawaited(loadLatestPhoto());
    }
  }

  /// Fills the tile with the newest photo. The first open of any camera
  /// asks for photo access once; later reads only check what the person
  /// gave, so a grant made in Settings shows without asking again. Denied,
  /// an empty library or a failed read leaves the image glyph.
  Future<void> loadLatestPhoto() async {
    if (_readingLatestPhoto || !mounted) return;
    _readingLatestPhoto = true;
    try {
      final photos = ref.read(latestPhotoServiceProvider);
      final store = ref.read(persistenceServiceProvider);
      final LatestPhotoAccess access;
      if (await store.readCameraPhotoAccessAsked()) {
        access = await photos.status();
      } else {
        await store.writeCameraPhotoAccessAsked();
        access = await photos.request();
      }
      final thumbnail = access == LatestPhotoAccess.denied
          ? null
          : await photos.latestThumbnail();
      _show(thumbnail);
    } on Object {
      _show(null);
    } finally {
      _readingLatestPhoto = false;
    }
  }

  void _show(Uint8List? thumbnail) {
    if (!mounted || listEquals(thumbnail, _latestPhoto)) return;
    setState(() {
      _latestPhoto = thumbnail;
      _galleryImage = thumbnail == null ? null : MemoryImage(thumbnail);
    });
  }
}
