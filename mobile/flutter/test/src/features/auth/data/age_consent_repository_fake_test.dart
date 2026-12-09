import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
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

  test('the answer belongs to the account, not the device', () async {
    var account = 'a';
    final repository = AgeConsentRepositoryFake(account: () => account);
    await repository.confirmAdult();
    expect(await repository.isDone(), isTrue);

    account = 'b';
    expect(await repository.isDone(), isFalse);
    expect(await AgeConsentRepositoryFake().isDone(), isFalse);

    account = 'a';
    expect(await repository.isDone(), isTrue);
  });

  test('asking a parent records the address and ends the step', () async {
    final repository = AgeConsentRepositoryFake();
    await repository.requestParentConsent('parent@example.com');

    expect(repository.parentRequests, <String>['parent@example.com']);
    expect(await repository.isDone(), isTrue);
  });

  test('a teen waits for approval until the parent answers', () async {
    final repository = AgeConsentRepositoryFake();
    expect(await repository.parentConsent(), isNull);
    await repository.requestParentConsent('parent@example.com');

    final waiting = await repository.parentConsent();
    expect(waiting?.state, ParentConsentState.pending);
    expect(waiting?.parentEmail, 'parent@example.com');

    await repository.sendParentConsent('aunt@example.com');
    expect((await repository.parentConsent())?.parentEmail, 'aunt@example.com');

    repository.approve();
    expect((await repository.parentConsent())?.waiting, isFalse);
    await repository.sendParentConsent('someone@example.com');
    expect(repository.parentRequests, <String>[
      'parent@example.com',
      'aunt@example.com',
    ], reason: 'an approved account sends no new link');
  });
}
