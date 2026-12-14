import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:photo_manager/photo_manager.dart';

/// The photo library through `photo_manager`, images only, on iOS. Android
/// declares no photo permission (Google Play refuses READ_MEDIA_IMAGES for a
/// thumbnail), so there the tile stays an icon and picking goes through the
/// system photo picker. Bound by the prod entrypoint only; dev and CI ride
/// `LatestPhotoServiceFake`.
class LatestPhotoServiceLive implements LatestPhotoService {
  static bool get _android => defaultTargetPlatform == TargetPlatform.android;

  static const PermissionRequestOption _option = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );

  @override
  Future<LatestPhotoAccess> request() async => _android
      ? LatestPhotoAccess.denied
      : _access(
          await PhotoManager.requestPermissionExtend(requestOption: _option),
        );

  @override
  Future<LatestPhotoAccess> status() async => _android
      ? LatestPhotoAccess.denied
      : _access(await PhotoManager.getPermissionState(requestOption: _option));

  @override
  Future<Uint8List?> latestThumbnail({int size = 144}) async {
    if (_android) return null;
    final albums = await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: RequestType.image,
      filterOption: FilterOptionGroup(
        orders: const <OrderOption>[OrderOption()],
      ),
    );
    if (albums.isEmpty) return null;
    final newest = await albums.first.getAssetListRange(start: 0, end: 1);
    if (newest.isEmpty) return null;
    return newest.first.thumbnailDataWithSize(ThumbnailSize.square(size));
  }

  static LatestPhotoAccess _access(PermissionState state) => switch (state) {
    PermissionState.authorized => LatestPhotoAccess.granted,
    PermissionState.limited => LatestPhotoAccess.limited,
    _ => LatestPhotoAccess.denied,
  };
}
