import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:dio/dio.dart';

/// Try On over the API: `GET /posts/{id}/try-on` reads the look with the
/// caller's saved choice, `PUT /posts/{id}/try-on/choice` saves one,
/// `POST /posts/{id}/try-on/render` makes the photo-realistic picture.
class TryOnRepositoryApi implements TryOnRepository {
  const TryOnRepositoryApi(this._dio);

  final Dio _dio;

  static String lookPath(String postId) =>
      '/api/v1/posts/${Uri.encodeComponent(postId)}/try-on';

  static const String consentPath = '/api/v1/me/try-on-consent';

  @override
  Future<TryOnLook> look(String postId) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(lookPath(postId));
    return tryOnLookFromJson(response.data ?? <String, dynamic>{}, postId);
  });

  /// `POST /posts/{id}/try-on/fit`: 200 with the glb of the shopper's body in
  /// the garment, 202 while it is made. A 409 `no_measurements` is
  /// [NoMeasurementsError]; a 404 is the API's not-found.
  @override
  Future<TryOnFit> fit(String postId) async {
    try {
      final response = await mapApiErrors(
        () => _dio.post<Map<String, dynamic>>(
          '${lookPath(postId)}/fit',
          options: Options(
            validateStatus: (status) => status != null && status < 300,
          ),
        ),
      );
      final data = response.data ?? <String, dynamic>{};
      final glb = data['glb_url'];
      if (response.statusCode == 200 && data['status'] == 'ready') {
        if (glb is String && glb.isNotEmpty) return TryOnFit.ready(glb);
        // Ready without a body to show is not "still processing": polling on
        // would wait out the whole timeout for nothing.
        throw StateError('fit ready without a glb');
      }
      return const TryOnFit.processing();
    } on Object catch (error) {
      if (error is ApiFailure &&
          error.status == 409 &&
          error.code == 'no_measurements') {
        throw const NoMeasurementsError();
      }
      rethrow;
    }
  }

  /// `POST /posts/{id}/try-on/render`: 200 with the picture, 202 while it is
  /// made. A 409 `no_person` is [NoPersonError], a 409 `consent_required` is
  /// [ConsentRequiredError] and a 503 `capability_unavailable` is
  /// [RenderUnavailableError]; a 429 is the API's rate limit.
  @override
  Future<TryOnRender> render(
    String postId, {
    String? fabricId,
    String? colourId,
  }) async {
    try {
      final response = await mapApiErrors(
        () => _dio.post<Map<String, dynamic>>(
          '${lookPath(postId)}/render',
          data: <String, Object?>{
            'fabric_id': ?fabricId,
            'colour_id': ?colourId,
          },
        ),
      );
      final render = tryOnRenderFromJson(response.data);
      if (render == null) throw StateError('render without a picture');
      return render;
    } on Object catch (error) {
      if (error is ApiFailure) {
        if (error.status == 409 && error.code == 'no_person') {
          throw NoPersonError(
            next: error.details?['next'] == NoPersonError.chooseLook
                ? NoPersonError.chooseLook
                : NoPersonError.capturePhoto,
          );
        }
        if (error.status == 409 && error.code == 'consent_required') {
          throw const ConsentRequiredError();
        }
        if (error.status == 503 && error.code == 'capability_unavailable') {
          throw const RenderUnavailableError();
        }
      }
      rethrow;
    }
  }

  @override
  Future<PhotoConsent> photoConsent() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(consentPath);
    return PhotoConsent.fromJson(response.data);
  });

  @override
  Future<void> setPhotoConsent({required bool allowed}) =>
      mapApiErrors(() async {
        await _dio.put<Map<String, dynamic>>(
          consentPath,
          data: <String, Object?>{'try_on_photo_consent': allowed},
        );
      });

  @override
  Future<void> deleteRender(String postId) => mapApiErrors(() async {
    await _dio.delete<Object>('${lookPath(postId)}/render');
  });

  @override
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  }) => mapApiErrors(() async {
    await _dio.put<Map<String, dynamic>>(
      '${lookPath(postId)}/choice',
      data: <String, Object?>{'fabric_id': fabricId, 'colour_id': colourId},
    );
  });
}

/// A `GET /posts/{id}/try-on` body as the screen's look. A colour whose tone
/// the app has no garment variable for, or a fit point on a region it does
/// not measure, is left out.
TryOnLook tryOnLookFromJson(Map<String, dynamic> json, String postId) {
  final designer = mapOf(json['designer']);
  final price = json['price'] is Map ? mapOf(json['price']) : null;
  final choice = json['choice'] is Map ? mapOf(json['choice']) : null;
  final displayName = (designer['display_name'] as String? ?? '').trim();
  return TryOnLook(
    id: json['post_id'] as String? ?? postId,
    designer: displayName.isNotEmpty
        ? displayName
        : designer['username'] as String? ?? '',
    city: (json['city'] as String? ?? '').trim(),
    title: json['title'] as String? ?? '',
    fabrics: <TryOnFabric>[
      for (final f in listOf(json['fabrics']))
        if (f['id'] is String && f['name'] is String)
          TryOnFabric(id: f['id'] as String, name: f['name'] as String),
    ],
    colours: <TryOnColour>[
      for (final c in listOf(json['colours']))
        if (c['id'] is String && c['name'] is String)
          if (_tone(c['tone']) case final tone?)
            TryOnColour(
              id: c['id'] as String,
              name: c['name'] as String,
              tone: tone,
            ),
    ],
    fitPoints: <TryOnFitPoint>[
      for (final p in listOf(json['fit_points']))
        if (p['garment_max_cm'] is num)
          if (_region(p['region']) case final region?)
            TryOnFitPoint(
              region: region,
              garmentMaxCm: (p['garment_max_cm'] as num).toDouble(),
            ),
    ],
    sizeLabel: json['size_label'] as String? ?? '',
    sizeNote: json['size_note'] as String? ?? '',
    leadDays: (json['lead_days'] as num?)?.toInt() ?? 0,
    priceCents: (price?['amount_minor'] as num?)?.toInt(),
    currency: price?['currency'] as String?,
    renderUrl: switch (json['render_url']) {
      final String url when url.isNotEmpty => url,
      _ => null,
    },
    savedFabricId: choice?['fabric_id'] as String?,
    savedColourId: choice?['colour_id'] as String?,
    garment3d: garment3dFromJson(json['garment_3d']),
    render: tryOnRenderFromJson(json['render']),
  );
}

GarmentTone? _tone(Object? name) =>
    GarmentTone.values.where((t) => t.name == name).firstOrNull;

BodyRegion? _region(Object? name) =>
    BodyRegion.values.where((r) => r.name == name).firstOrNull;
