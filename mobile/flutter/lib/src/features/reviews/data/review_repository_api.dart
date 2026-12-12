import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:dio/dio.dart';

/// The real review repository: `GET /profiles/{username}/reviews`, `GET
/// /posts/{id}/reviews`, `POST /requests/{id}/review` (photos through
/// `POST /requests/{id}/review-photos/tickets`) and `POST /reviews/{id}/reply`.
class ReviewRepositoryApi implements ReviewRepository {
  ReviewRepositoryApi({required Dio dio, MediaUploader? uploader})
    : _dio = dio,
      _uploader = uploader ?? MediaUploader(dio);

  final Dio _dio;
  final MediaUploader _uploader;

  @override
  Future<ReviewPage> page(
    ReviewScope scope, {
    String? cursor,
    int limit = 20,
  }) async {
    final path = switch (scope) {
      DesignerReviews(:final username) =>
        '/api/v1/profiles/${Uri.encodeComponent(username)}/reviews',
      LookReviews(:final postId) =>
        '/api/v1/posts/${Uri.encodeComponent(postId)}/reviews',
    };
    final response = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: <String, Object?>{'limit': limit, 'cursor': ?cursor},
    );
    return ReviewPage.fromJson(response.data!);
  }

  @override
  Future<Review> create(
    String orderId, {
    required int rating,
    required String body,
    List<String> photoPaths = const <String>[],
  }) async {
    final ids = photoPaths.isEmpty
        ? const <String>[]
        : await _uploader.uploadAll(
            <UploadSource>[for (final path in photoPaths) UploadSource(path)],
            ticketPath: '/api/v1/requests/$orderId/review-photos/tickets',
          );
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/requests/$orderId/review',
      data: <String, Object?>{
        'rating': rating,
        'body': body,
        'photo_ids': ids,
      },
    );
    return Review.fromJson(response.data!);
  }

  @override
  Future<Review> reply(String reviewId, String body) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/reviews/$reviewId/reply',
      data: <String, Object?>{'body': body},
    );
    return Review.fromJson(response.data!);
  }
}
