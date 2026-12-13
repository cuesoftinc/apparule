import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A sketch drawn on the canvas, sent as a PNG held in memory.
class SketchPng extends UploadSource {
  SketchPng(this.png) : super('sketch.png');

  final List<int> png;

  @override
  Future<List<int>> bytes() async => png;

  @override
  String get mimeType => 'image/png';
}

/// The designer's sketches: sent, listed and attached to posts.
abstract class SketchRepository {
  /// Uploads [image] (kind `sketch`) and asks for a 3D garment from it. The
  /// sketch comes back queued.
  Future<GarmentSketch> create({
    required UploadSource image,
    required String title,
    String? wearerHint,
  });

  /// The designer's sketches with their status, newest first.
  Future<List<GarmentSketch>> list();

  /// Attaches the ready [sketchId] garment to the designer's post.
  Future<void> attachToPost({
    required String postId,
    required String sketchId,
  });
}

/// Overridden per entrypoint (di.dart): the API, or the fake on dev.
final Provider<SketchRepository> sketchRepositoryProvider =
    Provider<SketchRepository>(
      (ref) => throw UnimplementedError(
        'sketchRepositoryProvider is overridden by fakeRepositoryOverrides',
      ),
    );
