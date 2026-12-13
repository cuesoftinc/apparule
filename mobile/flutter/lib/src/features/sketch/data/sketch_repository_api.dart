import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:dio/dio.dart';

/// Sketches over the API: the image goes up through the upload flow with
/// kind `sketch`, `POST /designer/garment-sketches` asks for the garment,
/// `GET /designer/garment-sketches` lists them and
/// `POST /posts/{id}/garment-3d` attaches a ready one to a post.
class SketchRepositoryApi implements SketchRepository {
  SketchRepositoryApi(this._dio, {MediaUploader? uploader})
    : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;

  static const String sketchesPath = '/api/v1/designer/garment-sketches';

  static String attachPath(String postId) =>
      '/api/v1/posts/${Uri.encodeComponent(postId)}/garment-3d';

  @override
  Future<GarmentSketch> create({
    required UploadSource image,
    required String title,
    String? wearerHint,
  }) => mapApiErrors(() async {
    final imageKey = await _uploader.upload(image, kind: 'sketch');
    final response = await _dio.post<Map<String, dynamic>>(
      sketchesPath,
      data: <String, Object?>{
        'image_key': imageKey,
        'title': title,
        'wearer_hint': ?wearerHint,
      },
    );
    return GarmentSketch.fromJson(response.data ?? <String, dynamic>{});
  });

  @override
  Future<List<GarmentSketch>> list() => mapApiErrors(() async {
    final response = await _dio.get<Object>(sketchesPath);
    final data = response.data;
    final items = switch (data) {
      final List<dynamic> list => list,
      final Map<String, dynamic> map => map['items'] as List<dynamic>? ?? [],
      _ => const <dynamic>[],
    };
    return <GarmentSketch>[
      for (final item in items)
        if (item is Map<String, dynamic> && item['id'] is String)
          GarmentSketch.fromJson(item),
    ];
  });

  @override
  Future<void> attachToPost({
    required String postId,
    required String sketchId,
  }) => mapApiErrors(() async {
    await _dio.post<Object>(
      attachPath(postId),
      data: <String, Object?>{'sketch_id': sketchId},
    );
  });
}
