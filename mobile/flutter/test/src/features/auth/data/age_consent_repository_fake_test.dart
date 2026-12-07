import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('a fresh device has not passed the age step', () async {
    expect(await AgeConsentRepositoryFake().isDone(), isFalse);
  });

  test('confirming 18 or older ends the step and persists it', () async {
    final repository = AgeConsentRepositoryFake();
    await repository.confirmAdult();

    expect(await repository.isDone(), isTrue);
    expect(await AgeConsentRepositoryFake().isDone(), isTrue);
    expect(repository.parentRequests, isEmpty);
  });

  test('asking a parent records the address and ends the step', () async {
    final repository = AgeConsentRepositoryFake();
    await repository.requestParentConsent('parent@example.com');

    expect(repository.parentRequests, <String>['parent@example.com']);
    expect(await repository.isDone(), isTrue);
  });
}
