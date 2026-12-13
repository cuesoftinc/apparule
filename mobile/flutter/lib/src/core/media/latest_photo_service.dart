import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'latest_photo_service.g.dart';

/// What the person let the app read of the photo library. [limited] is iOS
/// limited access or Android 14 partial access: only the chosen photos show.
enum LatestPhotoAccess { granted, limited, denied }

/// The photo-library seam behind the story camera's gallery tile: the
/// newest photo as a small thumbnail. `LatestPhotoServiceLive` reads the
/// library through `photo_manager`; `LatestPhotoServiceFake` serves a
/// bundled sample so simulators, CI and the dev flavor need no library.
abstract class LatestPhotoService {
  /// Asks for photo-library read access (the system prompt shows only while
  /// the person has not answered yet) and resolves to what was given.
  Future<LatestPhotoAccess> request();

  /// What access is now, never prompting; reads a grant made in Settings.
  Future<LatestPhotoAccess> status();

  /// The newest photo as a square thumbnail of [size] px, or null when the
  /// library holds no photo or access is not given.
  Future<Uint8List?> latestThumbnail({int size = 144});
}

/// Overridden per entrypoint (di.dart): the fake set carries
/// `LatestPhotoServiceFake`; prod swaps in `LatestPhotoServiceLive`.
@Riverpod(keepAlive: true)
LatestPhotoService latestPhotoService(Ref ref) => throw UnimplementedError(
  // l10n-ok
  'latestPhotoService must be overridden with a live or fake implementation',
);
