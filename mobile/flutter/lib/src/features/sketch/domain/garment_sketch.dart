import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:flutter/foundation.dart';

/// A designer's sketch and the 3D garment made from it.
@immutable
class GarmentSketch {
  const GarmentSketch({
    required this.id,
    required this.title,
    required this.status,
    this.previewUrl,
    this.glbUrl,
    this.baseColour,
  });

  factory GarmentSketch.fromJson(Map<String, dynamic> json) => GarmentSketch(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    status:
        Garment3dStatus.values
            .where((s) => s.name == json['status'])
            .firstOrNull ??
        Garment3dStatus.queued,
    previewUrl: _text(json['preview_url']),
    glbUrl: _text(json['glb_url']),
    baseColour: _text(json['base_colour']),
  );

  final String id;
  final String title;
  final Garment3dStatus status;
  final String? previewUrl;
  final String? glbUrl;
  final String? baseColour;

  /// A ready garment has a glb to preview and to attach to a post.
  bool get isReady => status == Garment3dStatus.ready && glbUrl != null;

  /// Still being made: the list asks again.
  bool get isPending =>
      status == Garment3dStatus.queued || status == Garment3dStatus.processing;

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;
}
