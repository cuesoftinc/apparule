import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The last picture made for each post and fabric and colour choice, held in
/// memory only: the picture is private to the shopper, so neither it nor its
/// signed URL is ever written to disk.
class TryOnPhotoCache {
  final Map<String, TryOnRender> _byVariant = <String, TryOnRender>{};

  static String _key(String postId, String? fabricId, String? colourId) =>
      '$postId|${fabricId ?? ''}|${colourId ?? ''}';

  TryOnRender? read(String postId, String? fabricId, String? colourId) =>
      _byVariant[_key(postId, fabricId, colourId)];

  void write(
    String postId,
    String? fabricId,
    String? colourId,
    TryOnRender render,
  ) {
    if (render.ready) _byVariant[_key(postId, fabricId, colourId)] = render;
  }

  /// Drops every picture of [postId] (the shopper deleted them).
  void forget(String postId) =>
      _byVariant.removeWhere((key, _) => key.startsWith('$postId|'));
}

/// The app-wide in-memory cache of Try On pictures.
final Provider<TryOnPhotoCache> tryOnPhotoCacheProvider =
    Provider<TryOnPhotoCache>((ref) => TryOnPhotoCache());
