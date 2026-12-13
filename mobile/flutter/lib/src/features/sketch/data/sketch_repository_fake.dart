import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';

/// In-memory sketches. Each [list] moves every unfinished sketch one step on
/// (queued, processing, ready), so polling in dev and in tests ends.
class SketchRepositoryFake implements SketchRepository {
  SketchRepositoryFake({List<GarmentSketch>? sketches, this.advances = true})
    : _sketches = <GarmentSketch>[...?sketches];

  /// Whether each [list] moves unfinished sketches on; false holds them.
  final bool advances;

  final List<GarmentSketch> _sketches;

  /// What was sent and attached, for tests to read.
  final List<({String title, String? wearerHint, int bytes})> created = [];
  final List<({String postId, String sketchId})> attached = [];

  int _sequence = 0;

  @override
  Future<GarmentSketch> create({
    required UploadSource image,
    required String title,
    String? wearerHint,
  }) async {
    final bytes = (await image.bytes()).length;
    created.add((title: title, wearerHint: wearerHint, bytes: bytes));
    final sketch = GarmentSketch(
      id: 'sketch-local-${++_sequence}',
      title: title,
      status: Garment3dStatus.queued,
    );
    _sketches.insert(0, sketch);
    return sketch;
  }

  @override
  Future<List<GarmentSketch>> list() async {
    for (var i = 0; i < _sketches.length; i++) {
      final sketch = _sketches[i];
      if (!advances || !sketch.isPending) continue;
      final ready = sketch.status == Garment3dStatus.processing;
      _sketches[i] = GarmentSketch(
        id: sketch.id,
        title: sketch.title,
        status: ready ? Garment3dStatus.ready : Garment3dStatus.processing,
        previewUrl: ready ? '/demo/try-on-render.jpg' : null,
        glbUrl: ready ? 'https://example.test/sketch-garment.glb' : null,
        baseColour: ready ? '#8e9ab5' : null,
      );
    }
    return List<GarmentSketch>.unmodifiable(_sketches);
  }

  @override
  Future<void> attachToPost({
    required String postId,
    required String sketchId,
  }) async {
    attached.add((postId: postId, sketchId: sketchId));
  }
}
