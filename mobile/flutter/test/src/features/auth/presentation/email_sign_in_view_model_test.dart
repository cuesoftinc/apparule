import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/email_sign_in_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/throwing_auth_repository.dart';

void main() {
  ProviderContainer containerFor(AuthRepository repository) {
    final container = ProviderContainer(
      overrides: fakeRepositoryOverrides(authRepository: repository),
    );
    addTearDown(container.dispose);
    // The draft is keep-alive state the screens read; keep it mounted.
    container.listen(emailSignInDraftProvider, (_, _) {});
    return container;
  }

  group('EmailSignInViewModel', () {
    test('requestCode stores the draft and returns true', () async {
      final container = containerFor(AuthRepositoryFake());

      final sent = await container
          .read(emailSignInViewModelProvider.notifier)
          .requestCode('a@b.co');

      expect(sent, isTrue);
      expect(container.read(emailSignInViewModelProvider).hasError, isFalse);
      final draft = container.read(emailSignInDraftProvider);
      expect(draft?.address, 'a@b.co');
      expect(draft?.sent.resendAfter, const Duration(seconds: 30));
    });

    test(
      'a refused request returns false with the error and no draft',
      () async {
        final container = containerFor(
          ThrowingAuthRepository(
            const AuthException(AuthErrorCode.rateLimited),
          ),
        );

        final sent = await container
            .read(emailSignInViewModelProvider.notifier)
            .requestCode('a@b.co');

        expect(sent, isFalse);
        expect(container.read(emailSignInDraftProvider), isNull);
        expect(
          container.read(emailSignInViewModelProvider).error,
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.rateLimited,
          ),
        );
      },
    );

    test(
      'verifyCode errors on a wrong code and signs in on the right one',
      () async {
        final container = containerFor(AuthRepositoryFake());
        final session = container.listen(authSessionProvider, (_, _) {});
        expect(await container.read(authSessionProvider.future), isNull);
        final model = container.read(emailSignInViewModelProvider.notifier);
        await model.requestCode('a@b.co');

        await model.verifyCode('000000');
        expect(
          container.read(emailSignInViewModelProvider).error,
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.codeInvalid,
          ),
        );
        expect(container.read(emailSignInDraftProvider), isNotNull);

        model.clearError();
        expect(container.read(emailSignInViewModelProvider).hasError, isFalse);

        await model.verifyCode(AuthRepositoryFake.fakeEmailCode);
        await pumpEventQueue();
        expect(container.read(emailSignInViewModelProvider).hasError, isFalse);
        expect(session.read().value, AuthRepositoryFake.seedSession);
        expect(container.read(emailSignInDraftProvider), isNull);
      },
    );
  });
}
