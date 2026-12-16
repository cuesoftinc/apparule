import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show
        ConsentRequiredError,
        NoPersonError,
        PhotoConsent,
        RenderUnavailableError;
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The portrait was asked for before the account chose its body (a 409
/// `body_choice_required`): its clothing follows the body, so the app asks
/// Women or Men first and never guesses.
class BodyChoiceRequiredError implements Exception {
  const BodyChoiceRequiredError();
}

/// The photo-realistic portrait of the signed-in person on the Measure tab:
/// a diffusion render from their own front capture photo, made by the same
/// render service, and under the same privacy rules, as Try On. The picture
/// is a [TryOnRender]; its signed URL is never stored on the device.
abstract class PortraitRepository {
  /// The latest portrait: ready, or failed (the worker could not make it;
  /// Try Again asks for a new one). Null when none has been made or it is
  /// still being made.
  Future<TryOnRender?> latest();

  /// Asks for the portrait: ready, or still being made (ask again, the
  /// server answers from its cache). Throws [NoPersonError] (no front
  /// capture photo), [ConsentRequiredError], [BodyChoiceRequiredError] (no
  /// body chosen yet), [RenderUnavailableError], and the API's own rate-limit
  /// error.
  Future<TryOnRender> render();

  /// Whether the server holds the portrait asked for as failed: a read,
  /// never a new ask (asking again after a failure queues a new render).
  Future<TryOnRender?> failure();

  /// Removes the person's portraits.
  Future<void> deletePortrait();

  /// The person's stored answer about their photo going to the try-on
  /// provider (the answer Try On asks for too).
  Future<PhotoConsent> photoConsent();

  /// Records the answer to the photo consent.
  Future<void> setPhotoConsent({required bool allowed});
}

/// `POST/GET/DELETE /me/measure/portrait`; the consent is
/// `GET/PUT /me/try-on-consent`, the one answer Try On reads too.
class PortraitRepositoryApi implements PortraitRepository {
  const PortraitRepositoryApi(this._dio);

  final Dio _dio;

  static const String portraitPath = '/api/v1/me/measure/portrait';
  static const String consentPath = '/api/v1/me/try-on-consent';

  @override
  Future<TryOnRender?> latest() => mapApiErrors(() async {
    final response = await _dio.get<Object>(portraitPath);
    final render = tryOnRenderFromJson(response.data);
    return render != null && (render.ready || render.failed) ? render : null;
  });

  /// 200 with the picture, 202 while it is made. A 409 `no_person` is
  /// [NoPersonError], a 409 `consent_required` is [ConsentRequiredError], a
  /// 409 `body_choice_required` is [BodyChoiceRequiredError] (asked for with
  /// [handlesHeader]: this app asks which body to show) and a 503
  /// `capability_unavailable` is [RenderUnavailableError].
  @override
  Future<TryOnRender> render() async {
    try {
      final response = await mapApiErrors(
        () => _dio.post<Map<String, dynamic>>(
          portraitPath,
          options: Options(
            headers: <String, String>{handlesHeader: 'body_choice_required'},
          ),
        ),
      );
      final render = tryOnRenderFromJson(response.data);
      if (render == null) throw StateError('portrait without a picture');
      return render;
    } on Object catch (error) {
      if (error is ApiFailure) {
        if (error.status == 409 && error.code == 'no_person') {
          throw const NoPersonError();
        }
        if (error.status == 409 && error.code == 'consent_required') {
          throw const ConsentRequiredError();
        }
        if (error.status == 409 && error.code == 'body_choice_required') {
          throw const BodyChoiceRequiredError();
        }
        if (error.status == 503 && error.code == 'capability_unavailable') {
          throw const RenderUnavailableError();
        }
      }
      rethrow;
    }
  }

  @override
  Future<TryOnRender?> failure() => mapApiErrors(() async {
    final response = await _dio.get<Object>(portraitPath);
    final render = tryOnRenderFromJson(response.data);
    return render != null && render.failed ? render : null;
  });

  @override
  Future<void> deletePortrait() => mapApiErrors(() async {
    await _dio.delete<Object>(portraitPath);
  });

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
}

/// Overridden per entrypoint (di.dart): the API, or the fake on dev.
final Provider<PortraitRepository> portraitRepositoryProvider =
    Provider<PortraitRepository>(
      (ref) => throw UnimplementedError(
        'portraitRepositoryProvider is overridden by fakeRepositoryOverrides',
      ),
    );
