import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'age_gate.g.dart';

/// Whether this device has passed the age step. The router's first sign-in
/// redirect branches on it and primes it at boot, so the flag is resolved
/// by the time a sign-in evaluates the redirect.
@Riverpod(keepAlive: true)
class AgeGate extends _$AgeGate {
  @override
  Future<bool> build() {
    // The answer belongs to the signed-in account: ask again on a new session.
    ref.watch(authSessionProvider);
    return ref.watch(ageConsentRepositoryProvider).isDone();
  }

  /// 18 or older.
  Future<void> confirmAdult() async {
    await ref.read(ageConsentRepositoryProvider).confirmAdult();
    state = const AsyncData<bool>(true);
  }

  /// 13 to 17, with the parent's address: the account is held from here,
  /// so the approval is read again and the router keeps it on Parent
  /// Approval.
  Future<void> requestParentConsent(String parentEmail) async {
    await ref
        .read(ageConsentRepositoryProvider)
        .requestParentConsent(parentEmail);
    state = const AsyncData<bool>(true);
    ref.invalidate(parentConsentStatusProvider);
  }
}
