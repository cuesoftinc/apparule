import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// How wide a picture is drawn, in logical pixels: every picture is decoded at
/// its slot's width times the device pixel ratio (never past the screen's own
/// width or the 2048 px master), so a 40 pt avatar never holds a full photo in
/// memory, and a post picture loads the narrowest copy that covers the slot
/// (docs/flows/image-delivery.md).
abstract final class ImageWidth {
  /// Avatars and faces, up to 96 pt.
  static const double avatar = 96;

  /// Small thumbnails in rows, cards and notifications.
  static const double thumb = 160;

  /// Grid tiles and the small cards beside them (profile, Discover, shop):
  /// half the window, at least 160 and at most 300 pt. A grid cell is a third
  /// of the window and a Discover card under half, so both are covered; on a
  /// phone that is about 200 pt, which still loads the 640 rung, not the 1080.
  static double get tile {
    final view = PlatformDispatcher.instance.implicitView;
    final logical = view == null || view.devicePixelRatio <= 0
        ? 0.0
        : view.physicalSize.width / view.devicePixelRatio;
    return logical <= 0 ? 240 : (logical / 2).clamp(160, 300).toDouble();
  }

  /// A card or cover across the content column.
  static const double card = 600;

  /// A picture drawn edge to edge: decoded at the screen's own width.
  static const double screen = double.infinity;
}

/// One smaller copy of a remote picture: the API's `variants` (WebP, narrowest
/// first) beside the master `url`.
@immutable
class PictureRung {
  const PictureRung({required this.width, required this.url});

  final int width;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is PictureRung && other.width == width && other.url == url;

  @override
  int get hashCode => Object.hash(width, url);
}

/// The ladder in an API media item's `variants`, narrowest first.
List<PictureRung> pictureRungsFromJson(Object? json) => <PictureRung>[
  for (final item in json as List<dynamic>? ?? const <dynamic>[])
    if (item is Map<String, dynamic> &&
        item['width'] is int &&
        item['url'] is String)
      PictureRung(width: item['width'] as int, url: item['url'] as String),
]..sort((a, b) => a.width.compareTo(b.width));

/// The physical width a slot [width] logical pixels wide is decoded at.
@visibleForTesting
int decodeWidthFor(double width, {double? pixelRatio, double? screenWidth}) {
  final view = PlatformDispatcher.instance.implicitView;
  final ratio = pixelRatio ?? view?.devicePixelRatio ?? 3;
  final screen = screenWidth ?? view?.physicalSize.width ?? 0;
  final cap = math.min(screen > 0 ? screen : 2048, 2048).toDouble();
  final wanted = width.isFinite ? width * ratio : cap;
  return math.max(1, math.min(wanted, cap).round());
}

/// The narrowest rung at least [pixels] wide; null when none is (the master
/// is then the best there is).
@visibleForTesting
PictureRung? rungCovering(List<PictureRung> rungs, int pixels) {
  for (final rung in rungs) {
    if (rung.width >= pixels) return rung;
  }
  return null;
}

/// Resolves a seed media URL to an image provider decoded at [width] (an
/// [ImageWidth]). The §6 seed carries the URL form
/// `/social/looks/<post key>.jpg` and `/social/avatars/<username>.jpg` (and
/// `/demo/` for the body and try-on fixtures); the dev bundle ships those
/// pools under `assets/seed/dev/`. Absolute http(s) URLs (the phase-4 `*Remote` shape)
/// load over the network — the narrowest of [rungs] that covers the slot when
/// the API sent a ladder, falling back to the master if that copy fails — and
/// other absolute paths are device files — the C15 live picker's shape (a
/// session-local preview until the `*Remote` upload lands a served URL) — so
/// screens never branch on the source.
ImageProvider<Object> seedMediaImage(
  String url, {
  required double width,
  List<PictureRung> rungs = const <PictureRung>[],
}) {
  final pixels = decodeWidthFor(width);
  return ResizeImage(_source(url, pixels, rungs), width: pixels);
}

ImageProvider<Object> _source(
  String url,
  int pixels,
  List<PictureRung> rungs,
) {
  if (_remote(url)) {
    final rung = rungCovering(rungs, pixels);
    return rung == null
        ? _network(url)
        : FallbackImage(_cached(rung.url), _cached(url));
  }
  if (url.startsWith('/demo/') || url.startsWith('/social/')) {
    return AssetImage('assets/seed/dev$url');
  }
  if (url.startsWith('/')) {
    return FileImage(File(url));
  }
  return AssetImage(url);
}

bool _remote(String url) =>
    url.startsWith('http://') || url.startsWith('https://');

/// A signed link changes on every signing; the picture it names does not, so
/// the file is kept under the link without its signature (the store's
/// `X-Goog-Signature` or the CDN's `Signature`).
ImageProvider<Object> _network(String url) =>
    url.contains('Signature=') ? _cached(url) : NetworkImage(url);

/// A picture kept in the disk cache, under its link without a signature.
CachedNetworkImageProvider _cached(String url) => CachedNetworkImageProvider(
  url,
  cacheKey: url.contains('Signature=') ? url.split('?').first : url,
);

/// Whether [path] is a seed media path (`/social/` or `/demo/`).
bool isSeedMediaPath(String path) =>
    path.startsWith('/demo/') || path.startsWith('/social/');

/// The bytes of the seed media file at [path], from the dev bundle.
Future<List<int>> seedMediaBytes(String path) async =>
    (await rootBundle.load('assets/seed/dev$path')).buffer.asUint8List();

/// Nullable convenience for avatar slots (`null` stays initials).
ImageProvider<Object>? seedMediaImageOrNull(
  String? url, {
  required double width,
  List<PictureRung> rungs = const <PictureRung>[],
}) => url == null || url.isEmpty
    ? null
    : seedMediaImage(url, width: width, rungs: rungs);

/// A smaller copy of a picture with its master behind it: the copy loads, and
/// if it fails (a 404, a copy not yet in place) the master loads instead, so
/// a slot never stays empty for want of a rung. [P] is the providers' type
/// (CachedNetworkImageProvider in the app).
@immutable
class FallbackImage<P extends ImageProvider<P>>
    extends ImageProvider<FallbackImage<P>> {
  const FallbackImage(this.primary, this.fallback);

  final P primary;
  final P fallback;

  @override
  Future<FallbackImage<P>> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<FallbackImage<P>>(this);

  @override
  ImageStreamCompleter loadImage(
    FallbackImage<P> key,
    ImageDecoderCallback decode,
  ) => _FallbackCompleter(
    () => primary.loadImage(primary, decode),
    () => fallback.loadImage(fallback, decode),
  );

  @override
  bool operator ==(Object other) =>
      other is FallbackImage<P> &&
      other.primary == primary &&
      other.fallback == fallback;

  @override
  int get hashCode => Object.hash(primary, fallback);
}

class _FallbackCompleter extends ImageStreamCompleter {
  _FallbackCompleter(
    ImageStreamCompleter Function() first,
    this._second,
  ) {
    _follow(first(), last: false);
  }

  final ImageStreamCompleter Function() _second;

  void _follow(ImageStreamCompleter source, {required bool last}) {
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, synchronousCall) => setImage(image),
      onChunk: reportImageChunkEvent,
      onError: (error, stack) {
        source.removeListener(listener);
        if (!last) {
          _follow(_second(), last: true);
          return;
        }
        reportError(
          context: ErrorDescription('FallbackImage'),
          exception: error,
          stack: stack,
        );
      },
    );
    source.addListener(listener);
  }
}
