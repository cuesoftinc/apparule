import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Resolves a seed media URL to an image provider. The §6 seed carries the
/// URL form `/social/looks/<post key>.jpg` and `/social/avatars/<username>.jpg`
/// (and `/demo/` for the body and try-on fixtures); the dev bundle ships
/// those pools under `assets/seed/dev/`. Absolute
/// http(s) URLs (the phase-4 `*Remote` shape) load over the network
/// unchanged, and other absolute paths are device files — the C15 live
/// picker's shape (a session-local preview until the `*Remote` upload
/// lands a served URL) — so screens never branch on the source.
ImageProvider<Object> seedMediaImage(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    // A signed link changes on every read; the picture it names does not, so
    // the file is kept under the link without its signature.
    final signed = url.contains('X-Goog-Signature=');
    return CachedNetworkImageProvider(
      url,
      cacheKey: signed ? url.split('?').first : null,
    );
  }
  if (url.startsWith('/demo/') || url.startsWith('/social/')) {
    return AssetImage('assets/seed/dev$url');
  }
  if (url.startsWith('/')) {
    return FileImage(File(url));
  }
  return AssetImage(url);
}

/// Whether [path] is a seed media path (`/social/` or `/demo/`).
bool isSeedMediaPath(String path) =>
    path.startsWith('/demo/') || path.startsWith('/social/');

/// The bytes of the seed media file at [path], from the dev bundle.
Future<List<int>> seedMediaBytes(String path) async =>
    (await rootBundle.load('assets/seed/dev$path')).buffer.asUint8List();

/// Nullable convenience for avatar slots (`null` stays initials).
ImageProvider<Object>? seedMediaImageOrNull(String? url) =>
    url == null || url.isEmpty ? null : seedMediaImage(url);
