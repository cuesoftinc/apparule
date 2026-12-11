import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in person's 3D body (the Your Body screen and the Try On fit
/// read). The measurements come from the vault's newest scan; the views come
/// from the session's `views` once the server stores them (`body_views` in
/// its capabilities report), and until then a served body draws none.
abstract class BodyRepository {
  /// The body built from the newest saved scan, or null before the first.
  Future<BodyProfile?> currentBody();

  /// The 3D body fitted to the newest saved measurements, or null when there
  /// are none; a failed read throws.
  Future<Body3DModel?> body3d();
}

/// One saved vault session reduced to what a body needs.
typedef BodySource = ({
  String method,
  double? heightCm,
  Map<String, double> measurementsCm,
});

/// The newest scan that carries a height and every measure the body is
/// shaped by, hip included (C24 gives the women's set hip, so the body is
/// never shaped by a guessed hip); a manual session has no photos, so it
/// never builds a body.
/// [renders] and [modelUrl] are the views it is drawn with.
BodyProfile? bodyFromSessions(
  Iterable<BodySource> newestFirst, {
  BodyRenders renders = BodyRenders.none,
  String? modelUrl,
}) {
  for (final source in newestFirst) {
    final height = source.heightCm;
    if (source.method == 'manual' || height == null) continue;
    final cm = source.measurementsCm;
    final bust = cm['bust'];
    final chest = cm['chest'];
    final torso = bust ?? chest;
    final waist = cm['waist'];
    final hip = cm['hip'];
    final shoulder = cm['shoulder'];
    final trouser = cm['trouser_length'];
    if (torso == null ||
        waist == null ||
        hip == null ||
        shoulder == null ||
        trouser == null) {
      continue;
    }
    return BodyProfile(
      heightCm: height,
      torsoCm: torso,
      torsoRegion: bust != null ? BodyRegion.bust : BodyRegion.chest,
      waistCm: waist,
      hipCm: hip,
      shoulderCm: shoulder,
      trouserLengthCm: trouser,
      renders: renders,
      modelUrl: modelUrl,
    );
  }
  return null;
}

/// `GET /api/v1/me/sessions` (own vault, newest first) over the shared Dio
/// client; the bearer token rides the client's interceptor. A session's
/// `views` (`{front_url, side_url, back_url, model_url}`, null until the
/// server stores body views) are the views the body is drawn with.
class BodyRepositoryApi implements BodyRepository {
  const BodyRepositoryApi(this._dio);

  final Dio _dio;

  static const String sessionsPath = '/api/v1/me/sessions';
  static const String bodyPath = '/api/v1/me/body';

  /// `GET /api/v1/me/body`: `{status: ready, model_url, key}` or
  /// `{status: no_measurements}`.
  @override
  Future<Body3DModel?> body3d() async {
    final response = await _dio.get<Map<String, dynamic>>(bodyPath);
    final data = response.data;
    final url = data?['model_url'];
    if (data?['status'] != 'ready' || url is! String || url.isEmpty) {
      return null;
    }
    return Body3DModel(
      url: url,
      key: data?['key'] as String? ?? '',
      sex: data?['sex'] as String? ?? 'neutral',
      look: BodyLook.fromJson(data?['look']),
    );
  }

  @override
  Future<BodyProfile?> currentBody() async {
    // The fitted model draws the body; a failed read leaves the rendered views.
    final fitted = await body3d().then<Body3DModel?>(
      (model) => model,
      onError: (Object _) => null,
    );
    final response = await _dio.get<Map<String, dynamic>>(sessionsPath);
    final items = (response.data?['items'] as List<dynamic>?) ?? <dynamic>[];
    for (final session in items.whereType<Map<String, dynamic>>().where(
      _isSaved,
    )) {
      final views = session['views'] is Map<String, dynamic>
          ? session['views'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final body = bodyFromSessions(
        <BodySource>[_source(session)],
        renders: BodyRenders(
          front: _url(views['front_url']),
          side: _url(views['side_url']),
          back: _url(views['back_url']),
        ),
        modelUrl: fitted?.url ?? _url(views['model_url']),
      );
      if (body != null) return body;
    }
    return null;
  }

  static String? _url(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static bool _isSaved(Map<String, dynamic> session) =>
      session['status'] == 'complete';

  static BodySource _source(Map<String, dynamic> session) => (
    method: session['method'] as String? ?? '',
    heightCm: (session['input_height_cm'] as num?)?.toDouble(),
    measurementsCm: <String, double>{
      for (final row
          in (session['measurements'] as List<dynamic>? ?? <dynamic>[])
              .whereType<Map<String, dynamic>>())
        if (row['name'] is String && row['value_cm'] is num)
          row['name'] as String: (row['value_cm'] as num).toDouble(),
    },
  );
}

/// Saves what the 3D body wears (`PUT /api/v1/me/body/look`); the next read of
/// the body is built with it.
abstract class BodyLookRepository {
  Future<BodyLook> save(BodyLookChange change);
}

/// The look repository over the shared Dio client.
class BodyLookRepositoryApi implements BodyLookRepository {
  const BodyLookRepositoryApi(this._dio);

  final Dio _dio;

  static const String path = '/api/v1/me/body/look';

  @override
  Future<BodyLook> save(BodyLookChange change) async {
    final response = await _dio.put<Map<String, dynamic>>(
      path,
      data: change.toJson(),
    );
    return BodyLook.fromJson(response.data);
  }
}

/// The dev bundle's look: kept in memory, as there is no server to keep it.
class BodyLookRepositoryMemory implements BodyLookRepository {
  BodyLookRepositoryMemory([this.look = BodyLook.neutral]);

  BodyLook look;

  @override
  Future<BodyLook> save(BodyLookChange change) async => look = BodyLook(
    hair: change.hair ?? look.hair,
    hairColour: change.hairColour ?? look.hairColour,
    skinTone: change.skinTone ?? look.skinTone,
    skinToneChosen: look.skinToneChosen || change.skinTone != null,
  );
}

/// The look repository: the API when `API_URL` is defined, else memory.
final Provider<BodyLookRepository> bodyLookRepositoryProvider =
    Provider<BodyLookRepository>((ref) {
      if (const String.fromEnvironment('API_URL').isNotEmpty) {
        return BodyLookRepositoryApi(ref.watch(apiClientProvider));
      }
      return BodyLookRepositoryMemory();
    });

/// The body repository: the API when `API_URL` is defined (dev and prod
/// phone builds), else the vault. Tests override it.
final Provider<BodyRepository> bodyRepositoryProvider =
    Provider<BodyRepository>((ref) {
      if (const String.fromEnvironment('API_URL').isNotEmpty) {
        return BodyRepositoryApi(ref.watch(apiClientProvider));
      }
      return BodyRepositoryVault(
        ref.watch(measurementRepositoryProvider),
        () async =>
            (await ref.read(profileRepositoryProvider).me())?.bodyChoice,
      );
    });

/// The 3D body of the signed-in person (the `Body3D` widget reads it).
final FutureProvider<Body3DModel?> body3dProvider =
    FutureProvider.autoDispose<Body3DModel?>(
      (ref) => ref.watch(bodyRepositoryProvider).body3d(),
    );
