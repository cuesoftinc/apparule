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

  /// Records the answer: 18 or older, or 13 to 17 with the parent's address.
  /// Returns whether the step is done.
  Future<bool> submit(AgeBand band, {String? parentEmail}) async {
    if (state.isLoading) return false;
    state = const AsyncLoading<void>();
    try {
      final gate = ref.read(ageGateProvider.notifier);
      switch (band) {
        case AgeBand.adult:
          await gate.confirmAdult();
        case AgeBand.teen:
          await gate.requestParentConsent(parentEmail!);
      }
      state = const AsyncData<void>(null);
      return true;
    } on Object catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
      return false;
    }
  }

  /// Back out of the step: the account cannot go on without an answer, so
  /// this signs out and the router returns to the Welcome screen.
  Future<void> leave() => ref.read(authRepositoryProvider).signOut();
}
