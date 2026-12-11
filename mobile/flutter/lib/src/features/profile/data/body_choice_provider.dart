import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The body the signed-in person's pictures show (R118): what they chose, and
/// the Unisex body until they have. The capture guide traces that body.
final FutureProvider<BodyChoice> bodyChoiceProvider =
    FutureProvider.autoDispose<BodyChoice>(
      (ref) async =>
          (await ref.watch(profileRepositoryProvider).me())?.bodyChoice ??
          BodyChoice.neutral,
    );
