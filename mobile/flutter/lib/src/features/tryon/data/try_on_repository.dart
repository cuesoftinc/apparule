import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The shopper has no measurements yet, so no body can be fitted.
class NoMeasurementsError implements Exception {
  const NoMeasurementsError();

  @override
  String toString() => 'no_measurements';
}

/// There is nobody to draw yet: [next] says what is missing, `capture_photo`
/// (no photo and no measurements) or `choose_look` (measurements saved, no
/// body look chosen).
class NoPersonError implements Exception {
  const NoPersonError({this.next = capturePhoto});

  static const String capturePhoto = 'capture_photo';
  static const String chooseLook = 'choose_look';

  final String next;

  @override
  String toString() => 'no_person';
}

/// The stored answer to the photo consent (`GET /me/try-on-consent`): the
/// server keeps a plain yes or no, and the time of the last answer tells a
/// Not Now apart from a question never asked.
enum PhotoConsent {
  /// Never answered: the consent sheet may open on its own.
  unasked,

  /// Allowed: the photo may go to the try-on provider.
  allowed,

  /// Not Now was said: the sheet opens again only when the person asks.
  declined;

  /// Reads the API's answer: [allowed] is `try_on_photo_consent`, and an
  /// `updated_at` on a false one is a decline.
  static PhotoConsent fromJson(Map<String, dynamic>? json) {
    if (json?['try_on_photo_consent'] == true) return PhotoConsent.allowed;
    return json?['updated_at'] == null
        ? PhotoConsent.unasked
        : PhotoConsent.declined;
  }
}

/// The shopper has not yet allowed their photo to go to the try-on provider.
class ConsentRequiredError implements Exception {
  const ConsentRequiredError();

  @override
  String toString() => 'consent_required';
}

/// The photo-realistic picture is switched off on the server: Try On shows
/// the 3D view only.
class RenderUnavailableError implements Exception {
  const RenderUnavailableError();

  @override
  String toString() => 'capability_unavailable';
}

/// Where the fitting of a garment to the shopper's body stands.
@immutable
class TryOnFit {
  const TryOnFit.ready(String this.glbUrl) : processing = false;

  const TryOnFit.processing() : glbUrl = null, processing = true;

  /// A glb holding the shopper's 3D body and the garment fitted to them.
  final String? glbUrl;

  /// Still being fitted: ask again.
  final bool processing;
}

/// The looks a customer tries on and the choices they save.
abstract class TryOnRepository {
  /// The look for [postId] with its options and made-to-measure terms.
  Future<TryOnLook> look(String postId);

  /// Fits the post's 3D garment to the shopper's 3D body. Throws
  /// [NoMeasurementsError] when the shopper has none.
  Future<TryOnFit> fit(String postId);

  /// Asks for the photo-realistic picture of the shopper in the look with
  /// the chosen fabric and colour: ready, or still being made (ask again, the
  /// server answers from its cache). Throws [NoPersonError],
  /// [ConsentRequiredError], [RenderUnavailableError], and the API's own
  /// rate-limit and not-found errors.
  Future<TryOnRender> render(
    String postId, {
    String? fabricId,
    String? colourId,
  });

  /// The shopper's stored answer about their photo going to the try-on
  /// provider.
  Future<PhotoConsent> photoConsent();

  /// Records the shopper's answer to the photo consent.
  Future<void> setPhotoConsent({required bool allowed});

  /// Removes the shopper's pictures of the look.
  Future<void> deleteRender(String postId);

  /// Saves the chosen fabric and colour of the look; null where the garment
  /// offers none.
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  });
}

/// Overridden per entrypoint (di.dart): the API, or the fake on dev.
final Provider<TryOnRepository> tryOnRepositoryProvider =
    Provider<TryOnRepository>(
      (ref) => throw UnimplementedError(
        'tryOnRepositoryProvider is overridden by fakeRepositoryOverrides',
      ),
    );
