import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The shopper has no measurements yet, so no body can be fitted.
class NoMeasurementsError implements Exception {
  const NoMeasurementsError();

  @override
  String toString() => 'no_measurements';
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
