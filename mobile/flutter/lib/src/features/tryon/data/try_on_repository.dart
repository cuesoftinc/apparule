import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The looks a customer tries on and the choices they save.
abstract class TryOnRepository {
  /// The look for [postId] with its options and made-to-measure terms.
  Future<TryOnLook> look(String postId);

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
