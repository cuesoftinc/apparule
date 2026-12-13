import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/models/data/model_json.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real model calls over `/api/v1`: `/models`, `/me/model-profile`, the
/// bookings and the look tags.
class ModelsRepositoryApi implements ModelsRepository {
  ModelsRepositoryApi({required this._dio, MediaUploader? uploader})
    : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;

  Future<List<Map<String, dynamic>>> _all(
    String path, {
    Map<String, Object?> query = const <String, Object?>{},
  }) => fetchAll(_dio, path, query: query);

  @override
  Future<List<ModelSummary>> models({String? city, String? query}) =>
      mapApiErrors(
        () async => <ModelSummary>[
          for (final json in await _all(
            '/api/v1/models',
            query: <String, Object?>{
              if (city != null && city.isNotEmpty) 'city': city,
              if (query != null && query.isNotEmpty) 'q': query,
            },
          ))
            modelSummaryFromJson(json),
        ],
      );

  Future<PagedPage<T>> _page<T>(
    String path,
    T Function(Map<String, dynamic> json) from, {
    Map<String, Object?> query = const <String, Object?>{},
    String? cursor,
  }) => mapApiErrors(() async {
    final page = await fetchPage(
      _dio,
      path,
      query: query,
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<T>(<T>[
      for (final json in page.items) from(json),
    ], page.nextCursor);
  });

  @override
  Future<PagedPage<ModelSummary>> modelsPage({
    String? city,
    String? query,
    String? cursor,
  }) => _page<ModelSummary>(
    '/api/v1/models',
    modelSummaryFromJson,
    query: <String, Object?>{
      if (city != null && city.isNotEmpty) 'city': city,
      if (query != null && query.isNotEmpty) 'q': query,
    },
    cursor: cursor,
  );

  @override
  Future<ModelProfile> model(String username) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/models/${Uri.encodeComponent(username)}',
    );
    return modelProfileFromJson(response.data!);
  });

  @override
  Future<PagedPage<TaggedLook>> taggedLooksPage(
    String username, {
    String? cursor,
  }) => _page<TaggedLook>(
    '/api/v1/models/${Uri.encodeComponent(username)}/tagged-posts',
    taggedLookFromJson,
    cursor: cursor,
  );

  @override
  Future<MyModelProfile> myProfile() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/me/model-profile',
    );
    return myModelProfileFromJson(response.data!);
  });

  @override
  Future<MyModelProfile> saveMyProfile(MyModelProfile profile) =>
      mapApiErrors(() async {
        final response = await _dio.put<Map<String, dynamic>>(
          '/api/v1/me/model-profile',
          data: myModelProfileToJson(profile),
        );
        final saved = myModelProfileFromJson(response.data!);
        return saved.portfolio.isEmpty && profile.portfolio.isNotEmpty
            ? saved.copyWith(portfolio: profile.portfolio)
            : saved;
      });

  @override
  Future<PortfolioItem> addPortfolioItem({
    required PortfolioKind kind,
    required String title,
    required DateTime occurredOn,
    String? eventId,
    String? mediaUrl,
  }) => mapApiErrors(() async {
    // A picture from the device goes up first; a served picture is kept.
    final local =
        mediaUrl != null &&
        mediaUrl.startsWith('/') &&
        !isSeedMediaPath(mediaUrl);
    final mediaId = local
        ? await _uploader.upload(UploadSource(mediaUrl), kind: 'event_cover')
        : null;
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/me/model-profile/portfolio',
      data: <String, Object?>{
        'kind': kind.name,
        'title': title,
        'occurred_on': isoDay(occurredOn),
        'event_id': ?eventId,
        'media_id': ?mediaId,
        'media_url': ?(local ? null : mediaUrl),
      },
    );
    return portfolioItemFromJson(response.data!);
  });

  @override
  Future<void> removePortfolioItem(String id) => mapApiErrors(
    () => _dio.delete<void>('/api/v1/me/model-profile/portfolio/$id'),
  );

  @override
  Future<ModelBooking> requestBooking(
    String username,
    BookingRequest request,
  ) async {
    try {
      return await mapApiErrors(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/v1/models/${Uri.encodeComponent(username)}/bookings',
          data: <String, Object?>{
            'starts_on': isoDay(request.startsOn),
            if (request.endsOn != null) 'ends_on': isoDay(request.endsOn!),
            'event_id': ?request.eventId,
            if (request.note.isNotEmpty) 'note': request.note,
            'rate_offer_minor': ?request.rateOfferMinor,
            'currency': ?request.currency,
          },
          options: Options(
            headers: <String, Object?>{
              'Idempotency-Key':
                  '$username-${isoDay(request.startsOn)}-'
                  '${DateTime.now().microsecondsSinceEpoch}',
            },
          ),
        );
        return bookingFromJson(response.data!);
      });
    } on Object catch (error) {
      if (error is ApiFailure &&
          error.status == 409 &&
          error.code == 'date_taken') {
        throw const DateTakenError();
      }
      rethrow;
    }
  }

  @override
  Future<PagedPage<ModelBooking>> bookingsPage(
    BookingSide side, {
    BookingState? state,
    String? cursor,
  }) => _page<ModelBooking>(
    '/api/v1/me/bookings',
    bookingFromJson,
    query: <String, Object?>{'as': side.name, 'state': ?state?.name},
    cursor: cursor,
  );

  Future<ModelBooking> _act(String id, String action) async {
    try {
      return await mapApiErrors(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/v1/bookings/$id/$action',
        );
        return bookingFromJson(response.data!);
      });
    } on Object catch (error) {
      if (error is ApiFailure &&
          error.status == 409 &&
          error.code == 'date_taken') {
        throw const DateTakenError();
      }
      rethrow;
    }
  }

  @override
  Future<ModelBooking> accept(String id) => _act(id, 'accept');

  @override
  Future<ModelBooking> decline(String id) => _act(id, 'decline');

  @override
  Future<ModelBooking> cancel(String id) => _act(id, 'cancel');

  @override
  Future<List<ModelRef>> setPostModelTags(
    String postId,
    List<String> usernames,
  ) async {
    try {
      return await mapApiErrors(() async {
        final response = await _dio.put<Object?>(
          '/api/v1/posts/$postId/model-tags',
          data: <String, Object?>{'usernames': usernames},
        );
        final body = response.data;
        final tags = body is Map<String, dynamic>
            ? listOf(body['model_tags'] ?? body['items'])
            : const <Map<String, dynamic>>[];
        return <ModelRef>[for (final json in tags) modelRefFromJson(json)];
      });
    } on Object catch (error) {
      if (error is ApiFailure &&
          (error.status == 400 || error.status == 409 || error.status == 422)) {
        throw ModelTagError(error.message, code: error.code);
      }
      if (error is NoAccessError) {
        throw ModelTagError(error.message, code: error.reason);
      }
      rethrow;
    }
  }

  @override
  Future<void> removeMyTag(String postId) => mapApiErrors(
    () => _dio.delete<void>('/api/v1/posts/$postId/model-tags/me'),
  );
}
