import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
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
    if (ref.watch(authSessionProvider).value == null) return true;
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
