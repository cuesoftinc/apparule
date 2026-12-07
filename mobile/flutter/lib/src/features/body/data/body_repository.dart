import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in person's 3D body (the Your Body screen and the Try On fit
/// read). The measurements come from the vault's newest scan; the API stores
/// no rendered views or model yet, so a served body draws none.
abstract class BodyRepository {
  /// The body built from the newest saved scan, or null before the first.
  Future<BodyProfile?> currentBody();
}

/// One saved vault session reduced to what a body needs.
typedef BodySource = ({
  String method,
  double? heightCm,
  Map<String, double> measurementsCm,
});

/// The newest scan that carries a height and every measure the body shows;
/// a manual session has no photos, so it never builds a body. [renders] are
/// the views it is drawn with.
BodyProfile? bodyFromSessions(
  Iterable<BodySource> newestFirst, {
  BodyRenders renders = BodyRenders.none,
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
    );
  }
  return null;
}

/// The dev bundle's stand-in views, drawn over the sample vault (C35).
const BodyRenders kSampleBodyRenders = BodyRenders(
  front: '/demo/body-render-front.jpg',
  side: '/demo/body-render-side.jpg',
  back: '/demo/body-render-back.jpg',
);

/// Reads the vault through [MeasurementRepository], the same source the
/// vault screen uses, on the dev set (no `API_URL`): the sample vault drawn
/// with the dev bundle's stand-in views.
class BodyRepositoryVault implements BodyRepository {
  const BodyRepositoryVault(this._measurements);

  final MeasurementRepository _measurements;

  @override
  Future<BodyProfile?> currentBody() async {
    final sessions = await _measurements.vaultSessions();
    return bodyFromSessions(
      sessions.map(
        (session) => (
          method: session.method,
          heightCm: session.inputHeightCm,
          measurementsCm: <String, double>{
            for (final measurement in session.measurements)
              measurement.name: measurement.valueCm,
          },
        ),
      ),
      renders: kSampleBodyRenders,
    );
  }
}

/// `GET /api/v1/me/sessions` (own vault, newest first) over the shared Dio
/// client; the bearer token rides the client's interceptor.
class BodyRepositoryApi implements BodyRepository {
  const BodyRepositoryApi(this._dio);

  final Dio _dio;

  static const String sessionsPath = '/api/v1/me/sessions';

  @override
  Future<BodyProfile?> currentBody() async {
    final response = await _dio.get<Map<String, dynamic>>(sessionsPath);
    final items = (response.data?['items'] as List<dynamic>?) ?? <dynamic>[];
    return bodyFromSessions(
      items.whereType<Map<String, dynamic>>().where(_isSaved).map(_source),
    );
  }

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

/// Fixed body for tests and previews: Figma file A's Your Body numbers.
class BodyRepositoryFake implements BodyRepository {
  const BodyRepositoryFake({this.body = figmaBody});

  /// The Your Body frame: bust 36.5, waist 29.0, hips 41.0, height 5 ft 8 in,
  /// shoulder 15.0 and trouser length 40.0 inches, within 0.6 in.
  static const BodyProfile figmaBody = BodyProfile(
    heightCm: 172.7,
    torsoCm: 92.71,
    waistCm: 73.66,
    hipCm: 104.14,
    shoulderCm: 38.1,
    trouserLengthCm: 101.6,
    accuracyCm: 1.52,
    renders: kSampleBodyRenders,
  );

  final BodyProfile? body;

  @override
  Future<BodyProfile?> currentBody() async => body;
}

/// The body repository: the API when `API_URL` is defined (dev and prod
/// phone builds), else the vault. Tests override it.
final Provider<BodyRepository> bodyRepositoryProvider =
    Provider<BodyRepository>((ref) {
      if (const String.fromEnvironment('API_URL').isNotEmpty) {
        return BodyRepositoryApi(ref.watch(apiClientProvider));
      }
      return BodyRepositoryVault(ref.watch(measurementRepositoryProvider));
    });
