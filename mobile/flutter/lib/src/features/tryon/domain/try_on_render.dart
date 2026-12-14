import 'package:flutter/foundation.dart';

/// Who the picture shows: the shopper's own photo, or a render of their body.
enum TryOnPersonKind { photo, body }

/// The photo-realistic picture of the shopper in a look, as the API holds it:
/// ready with a signed [imageUrl], still being made, or [failed] (asking
/// again makes a new one). The URL is private to the shopper and never stored
/// on the device.
@immutable
class TryOnRender {
  const TryOnRender.ready({required String this.imageUrl, this.personKind})
    : ready = true,
      failed = false;

  const TryOnRender.rendering()
    : imageUrl = null,
      personKind = null,
      ready = false,
      failed = false;

  const TryOnRender.failed()
    : imageUrl = null,
      personKind = null,
      ready = false,
      failed = true;

  final bool ready;
  final bool failed;
  final String? imageUrl;
  final TryOnPersonKind? personKind;
}

/// A `render` object of the API (`status`, `image_url`, `person_kind`), or
/// null when it carries no picture or says nothing readable.
TryOnRender? tryOnRenderFromJson(Object? json) {
  if (json is! Map) return null;
  final status = json['status'];
  if (status == 'rendering') return const TryOnRender.rendering();
  if (status == 'failed') return const TryOnRender.failed();
  final url = json['image_url'];
  if (status == 'ready' && url is String && url.isNotEmpty) {
    return TryOnRender.ready(
      imageUrl: url,
      personKind: TryOnPersonKind.values
          .where((k) => k.name == json['person_kind'])
          .firstOrNull,
    );
  }
  return null;
}
