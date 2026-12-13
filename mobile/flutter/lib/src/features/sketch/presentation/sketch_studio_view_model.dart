import 'dart:async';

import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sketch_studio_view_model.g.dart';

/// How often the list is read again while a sketch is queued or processing.
final Provider<Duration> sketchPollIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 4),
);

/// The designer's sketches. While any is queued or processing the list is
/// read again every [sketchPollIntervalProvider], and stops once all are
/// ready or failed.
@riverpod
class SketchStudioViewModel extends _$SketchStudioViewModel {
  Timer? _timer;

  @override
  Future<List<GarmentSketch>> build() async {
    ref.onDispose(() => _timer?.cancel());
    final sketches = await ref.read(sketchRepositoryProvider).list();
    _schedule(sketches);
    return sketches;
  }

  void _schedule(List<GarmentSketch> sketches) {
    _timer?.cancel();
    if (!sketches.any((s) => s.isPending)) return;
    _timer = Timer(ref.read(sketchPollIntervalProvider), () {
      unawaited(refresh());
    });
  }

  /// Reads the list again; a failed read keeps what is shown and tries again
  /// while something is still pending.
  Future<void> refresh() async {
    try {
      final next = await ref.read(sketchRepositoryProvider).list();
      if (!ref.mounted) return;
      state = AsyncData<List<GarmentSketch>>(next);
      _schedule(next);
    } on Object {
      if (!ref.mounted) return;
      final shown = state.value;
      if (shown != null) _schedule(shown);
    }
  }

  /// Sends [image] to be made into a 3D garment, then lists it queued.
  Future<void> submit({
    required UploadSource image,
    required String title,
    String? wearerHint,
  }) async {
    await ref
        .read(sketchRepositoryProvider)
        .create(image: image, title: title, wearerHint: wearerHint);
    await refresh();
  }

  Future<void> attach({
    required String postId,
    required String sketchId,
  }) => ref
      .read(sketchRepositoryProvider)
      .attachToPost(postId: postId, sketchId: sketchId);
}
