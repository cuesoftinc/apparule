import 'dart:typed_data';

import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/utils/seed_media.dart';

/// Bundled-sample library (the `MediaPickerServiceFake` sibling): serves a
/// seed photo as the newest one, so simulators, CI and the dev flavor show
/// the gallery tile's picture without a photo library. Tests pass [access]
/// to script a denied or limited person and [photo] for their own bytes;
/// [requests] counts the prompts asked.
class LatestPhotoServiceFake implements LatestPhotoService {
  LatestPhotoServiceFake({
    this.access = LatestPhotoAccess.granted,
    this.photo,
  });

  /// What the person gives; it applies from the first [request].
  LatestPhotoAccess access;

  /// The newest photo; null serves the bundled sample.
  Uint8List? photo;

  /// How many times [request] was called.
  int requests = 0;

  static const String _sample = '/social/looks/adaora-lace-aso-ebi.jpg';

  @override
  Future<LatestPhotoAccess> request() async {
    requests++;
    return access;
  }

  @override
  Future<LatestPhotoAccess> status() async => access;

  @override
  Future<Uint8List?> latestThumbnail({int size = 144}) async {
    if (access == LatestPhotoAccess.denied) return null;
    return photo ?? Uint8List.fromList(await seedMediaBytes(_sample));
  }
}
