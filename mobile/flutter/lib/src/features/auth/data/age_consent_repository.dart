import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'age_consent_repository.g.dart';

/// The age step's data seam: `AgeConsentRepositoryApi` records the band on the
/// account and the engine emails the parent, `AgeConsentRepositoryFake` keeps
/// it on the device.
abstract class AgeConsentRepository {
  /// Whether the signed-in account has answered the age question; throws
  /// when that cannot be read, so a failed read is never taken as no answer.
  Future<bool> isDone();

  /// Whether the signed-in adult account has yet to choose the body its 3D
  /// models show (R118); a failed read counts as nothing owed.
  Future<bool> bodyOwed();

  /// 18 or older: records the answer and ends the step.
  Future<void> confirmAdult();

  /// 13 to 17: emails the parent or guardian at [parentEmail] a link to
  /// approve the account and ends the step.
  Future<void> requestParentConsent(String parentEmail);

  /// The signed-in account's parent approval; null for an account that needs
  /// none (18 or older, or not answered yet).
  Future<ParentConsentStatus?> parentConsent();

  /// Emails a new approval link to [parentEmail]; it replaces every earlier
  /// link.
  Future<ParentConsentStatus?> sendParentConsent(String parentEmail);
}

/// Overridden per entrypoint (di.dart).
@Riverpod(keepAlive: true)
AgeConsentRepository ageConsentRepository(Ref ref) => throw UnimplementedError(
  'ageConsentRepository must be overridden with a *Fake implementation',
);
