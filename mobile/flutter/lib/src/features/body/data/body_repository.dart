import 'dart:math' as math;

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

/// The server could not build the 3D body; [reason] is its code.
class BodyBuildFailed implements Exception {
  const BodyBuildFailed(this.reason);

  final String reason;

  @override
  String toString() => 'BodyBuildFailed($reason)';
}

/// 2 s, then 3 s, 4.5 s and on to 15 s between two asks of a body that is
/// still building.
Future<void> bodyPollPause(int attempt) => Future<void>.delayed(
  Duration(
    milliseconds: (2000 * math.pow(1.5, attempt)).clamp(0, 15000).toInt(),
  ),
);

/// True while the server fits the body: the Your Body stage says so.
class BodyBuilding extends Notifier<bool> {
  @override
  bool build() => false;

  // The repository tells it from an ask that outlives the widget: ignore a
  // notifier that is gone.
  // ignore: use_setters_to_change_properties
  void set({required bool building}) => state = building;
}

final NotifierProvider<BodyBuilding, bool> bodyBuildingProvider =
    NotifierProvider<BodyBuilding, bool>(BodyBuilding.new);

/// One saved vault session reduced to what a body needs.
typedef BodySource = ({
  String method,
  double? heightCm,
  Map<String, double> measurementsCm,
});

/// The newest scan that carries a height and every measure the body is
/// shaped by, hip included (C24 gives the women's set hip, so the body is
/// never shaped by a guessed hip); a manual session builds a body too once it
/// carries a height (R130).
/// [renders] and [modelUrl] are the views it is drawn with.
BodyProfile? bodyFromSessions(
  Iterable<BodySource> newestFirst, {
  BodyRenders renders = BodyRenders.none,
  String? modelUrl,
}) {
  for (final source in newestFirst) {
    final height = source.heightCm;
    if (height == null) continue;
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
  const BodyRepositoryApi(
    this._dio, {
    this.onBuilding,
    this.pause = bodyPollPause,
  });

  final Dio _dio;

  /// Told true while the server is still fitting the body, false once it is
  /// not (ready, failed or given up).
  final void Function({required bool building})? onBuilding;

  /// Waits before the next ask of a body still building; the n-th ask is 0.
  final Future<void> Function(int attempt) pause;

  /// A body not built after this many asks (about 10 minutes) is an error.
  static const int maxPolls = 45;

  static const String sessionsPath = '/api/v1/me/sessions';
  static const String bodyPath = '/api/v1/me/body';

  /// `GET /api/v1/me/body`: `{status: ready, model_url, key}`,
  /// `{status: no_measurements}`, `{status: building}` (asked again after a
  /// growing pause until it is ready) or `{status: failed, reason}` (thrown).
  @override
  Future<Body3DModel?> body3d() async {
    try {
      for (var attempt = 0; ; attempt++) {
        final response = await _dio.get<Map<String, dynamic>>(bodyPath);
        final data = response.data;
        final status = data?['status'];
        if (status == 'failed') {
          throw BodyBuildFailed(data?['reason'] as String? ?? 'build_failed');
        }
        if (status == 'building') {
          if (attempt >= maxPolls) throw const BodyBuildFailed('timed_out');
          onBuilding?.call(building: true);
          await pause(attempt);
          continue;
        }
        final url = data?['model_url'];
        if (status != 'ready' || url is! String || url.isEmpty) return null;
        return Body3DModel(
          url: url,
          key: data?['key'] as String? ?? '',
          sex: data?['sex'] as String? ?? 'neutral',
          look: BodyLook.fromJson(data?['look']),
        );
      }
    } finally {
      onBuilding?.call(building: false);
    }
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

/// Reads and saves what the 3D body wears (`PUT /api/v1/me/body/look`); the
/// next read of the body is built with it.
abstract class BodyLookRepository {
  /// The look as stored now, read once: it does not wait for the body to be
  /// built, so the picker opens while the body is still building.
  Future<BodyLook> load();

  Future<BodyLook> save(BodyLookChange change);
}

/// The look repository over the shared Dio client.
class BodyLookRepositoryApi implements BodyLookRepository {
  const BodyLookRepositoryApi(this._dio);

  final Dio _dio;

  static const String path = '/api/v1/me/body/look';

  /// `GET /api/v1/me/body/look` reads the look alone: unlike
  /// `GET /api/v1/me/body` it starts no body build and spends none of the
  /// body's limits.
  @override
  Future<BodyLook> load() async {
    final response = await _dio.get<Map<String, dynamic>>(path);
    return BodyLook.fromJson(response.data);
  }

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
  Future<BodyLook> load() async => look;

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

/// What the signed-in person's 3D body wears, read once (the look row and
/// the look sheet read it). A saved choice takes the look the save answered,
/// with no second read.
final AsyncNotifierProvider<BodyLookNotifier, BodyLook> bodyLookProvider =
    AsyncNotifierProvider.autoDispose<BodyLookNotifier, BodyLook>(
      BodyLookNotifier.new,
    );

/// Holds [bodyLookProvider]'s look.
class BodyLookNotifier extends AsyncNotifier<BodyLook> {
  @override
  Future<BodyLook> build() => ref.watch(bodyLookRepositoryProvider).load();

  /// Saves [change] and keeps the look the server answered.
  Future<BodyLook> save(BodyLookChange change) async {
    final look = await ref.read(bodyLookRepositoryProvider).save(change);
    state = AsyncData<BodyLook>(look);
    return look;
  }
}

/// The body repository: the API when `API_URL` is defined (dev and prod
/// phone builds), else the vault. Tests override it.
final Provider<BodyRepository> bodyRepositoryProvider =
    Provider<BodyRepository>((ref) {
      if (const String.fromEnvironment('API_URL').isNotEmpty) {
        return BodyRepositoryApi(
          ref.watch(apiClientProvider),
          onBuilding: ({required building}) =>
              ref.read(bodyBuildingProvider.notifier).set(building: building),
        );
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
