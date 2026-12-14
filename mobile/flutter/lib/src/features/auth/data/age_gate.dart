import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'age_gate.g.dart';

/// Whether the signed-in account has answered the age question (D72): the
/// answer is the account's, read again for every session, so a second
/// account on the same device is asked and one that answered is not. The
/// sign-in redirect waits while it reads and goes on when the read fails.
@Riverpod(keepAlive: true)
class AgeGate extends _$AgeGate {
  @override
  Future<bool> build() async {
    // The account, not its name or picture: a kept session refreshed behind
    // the launch must not read the answer again (N250).
    if (ref.watch(
          authSessionProvider.select((session) => session.value?.uid),
        ) ==
        null) {
      return true;
    }
    return ref.watch(ageConsentRepositoryProvider).isDone();
  }

  /// 18 or older.
  Future<void> confirmAdult() async {
    await ref.read(ageConsentRepositoryProvider).confirmAdult();
    state = const AsyncData<bool>(true);
    ref.invalidate(bodyGateProvider);
  }

  /// Under 13: the engine refuses and stores nothing, and the gate stays as
  /// it was (the account has not answered). Only the engine's own `under_13`
  /// refusal is swallowed.
  Future<void> declareUnder13() async {
    try {
      await ref.read(ageConsentRepositoryProvider).declareUnder13();
    } on Object catch (error) {
      if (apiErrorCode(error) != 'under_13') rethrow;
    }
  }

  /// 13 to 17, with the parent's name and address: the account is held from
  /// here, so the approval is read again and the router keeps it on Parent
  /// Approval.
  Future<void> requestParentConsent(
    String parentEmail, {
    required String parentName,
  }) async {
    await ref
        .read(ageConsentRepositoryProvider)
        .requestParentConsent(parentEmail, parentName: parentName);
    state = const AsyncData<bool>(true);
    ref.invalidate(parentConsentStatusProvider);
  }
}

/// Whether the signed-in adult account still owes the body step (R118): read
/// from the account, so it runs for every account that has not chosen a body,
/// however it reached the app. A failed read lets the account go on.
final bodyGateProvider = AsyncNotifierProvider<BodyGate, bool>(BodyGate.new);

class BodyGate extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    if (ref.watch(
          authSessionProvider.select((session) => session.value?.uid),
        ) ==
        null) {
      return false;
    }
    try {
      return await ref.watch(ageConsentRepositoryProvider).bodyOwed();
    } on Object {
      return false;
    }
  }

  /// The step ended: the body is chosen, or the one already read was kept.
  void done() => state = const AsyncData<bool>(false);
}
