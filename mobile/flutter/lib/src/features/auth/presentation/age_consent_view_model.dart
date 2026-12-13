import 'dart:async';

import 'package:apparule/src/features/auth/data/age_gate.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/age_band.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'age_consent_view_model.g.dart';

/// The age step's ViewModel (1:1 with `AgeConsentScreen`): idle → loading →
/// idle/error around the answer being recorded.
@riverpod
class AgeConsentViewModel extends _$AgeConsentViewModel {
  @override
  FutureOr<void> build() {}

  /// Records the answer: 18 or older, or 13 to 17 with the parent's address
  /// and name. Returns whether the step is done. Under 13 is never recorded:
  /// use [declareUnder13].
  Future<bool> submit(
    AgeBand band, {
    String? parentEmail,
    String? parentName,
  }) async {
    if (state.isLoading) return false;
    state = const AsyncLoading<void>();
    try {
      final gate = ref.read(ageGateProvider.notifier);
      switch (band) {
        case AgeBand.adult:
          await gate.confirmAdult();
        case AgeBand.teen:
          await gate.requestParentConsent(
            parentEmail!,
            parentName: parentName!,
          );
        case AgeBand.under13:
          return false;
      }
      state = const AsyncData<void>(null);
      return true;
    } on Object catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
      return false;
    }
  }

  /// Tells the engine the account is under 13: it refuses and stores nothing,
  /// and nothing is kept on the device. The screen shows its refusal whether
  /// or not the engine answered, since there is nothing to record either way.
  Future<void> declareUnder13() async {
    try {
      await ref.read(ageGateProvider.notifier).declareUnder13();
    } on Object {
      // Nothing is stored for an under-13 answer, so a failed call changes
      // nothing: the refusal shows and Sign Out is the way on.
    }
  }

  /// Back out of the step: the account cannot go on without an answer, so
  /// this signs out and the router returns to the Welcome screen.
  Future<void> leave() => ref.read(authRepositoryProvider).signOut();
}
