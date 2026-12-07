import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'age_consent_repository.g.dart';

/// The age step's data seam: `AgeConsentRepositoryApi` records the band on the
/// account, `AgeConsentRepositoryFake` keeps a local flag.
abstract class AgeConsentRepository {
  /// Whether this device has already passed the age step.
  Future<bool> isDone();

  /// 18 or older: records the answer and ends the step.
  Future<void> confirmAdult();

  /// 13 to 17: asks the parent or guardian at [parentEmail] to approve the
  /// account and ends the step.
  Future<void> requestParentConsent(String parentEmail);
}

/// Overridden per entrypoint (di.dart).
@Riverpod(keepAlive: true)
AgeConsentRepository ageConsentRepository(Ref ref) => throw UnimplementedError(
  'ageConsentRepository must be overridden with a *Fake implementation',
);
