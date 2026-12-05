import 'package:apparule/src/core/ui/google_auth_button.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/throwing_auth_repository.dart';

void main() {
  group('SignInScreen (C1)', () {
    testWidgets(
      'renders wordmark, tagline, the provider CTAs, and legal links',
      (tester) async {
        await tester.pumpApp(const SignInScreen());

        expect(find.text('Apparule'), findsOneWidget);
        expect(
          find.text('Precision measurement meets social fashion'),
          findsOneWidget,
        );
        // One Google CTA, and Apple only where it is offered (iOS, web).
        expect(find.byType(GoogleAuthButton), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.byType(AppleAuthButton), findsNothing);
        expect(find.text('Continue with Email'), findsOneWidget);
        // Legal-link canon: both policies, inline in the footer.
        expect(
          find.textContaining(
            'By continuing you agree to our',
            findRichText: true,
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Terms', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('Privacy Policy', findRichText: true),
          findsOneWidget,
        );
        // Nothing from the retired password world (flows/auth.md §5): the
        // only field is the email address, and nothing hides its text.
        expect(
          find.byWidgetPredicate((w) => w is TextField && w.obscureText),
          findsNothing,
        );
      },
    );

    testWidgets('the CTA triggers the repository sign-in', (tester) async {
      final repository = AuthRepositoryFake();
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: repository,
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(
        await repository.restoreSession(),
        AuthRepositoryFake.seedSession,
      );
    });

    testWidgets('a network failure renders the offline notice (flows §4)', (
      tester,
    ) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.network),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(
        find.text("You're offline — check your connection and try again."),
        findsOneWidget,
      );
    });

    testWidgets('a disabled account renders its notice (flows §4)', (
      tester,
    ) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.userDisabled),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(find.text('This account has been disabled.'), findsOneWidget);
    });

    testWidgets('a refused device check asks for an app update', (
      tester,
    ) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.proofRequired),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(
        find.text(
          "We couldn't confirm this is the Apparule app. "
          'Update the app and try again.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unavailable device check asks to try again later', (
      tester,
    ) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.proofUnavailable),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(
        find.text("We can't check this right now. Try again in a few minutes."),
        findsOneWidget,
      );
    });

    testWidgets('a dismissed sheet leaves the screen unchanged (flows §4)', (
      tester,
    ) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.canceled),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(
        find.text("You're offline — check your connection and try again."),
        findsNothing,
      );
      expect(
        find.text('Something went wrong signing you in. Try again.'),
        findsNothing,
      );
    });
  });

  group('SignInScreen Apple and emailed code', () {
    testWidgets('shows the Apple CTA when offered and it signs in', (
      tester,
    ) async {
      final repository = AuthRepositoryFake();
      await tester.pumpApp(
        const SignInScreen(showApple: true),
        authRepository: repository,
      );
      expect(find.byType(AppleAuthButton), findsOneWidget);
      await tester.tap(find.text('Continue with Apple'));
      await tester.pump();
      expect(
        await repository.restoreSession(),
        AuthRepositoryFake.seedSession,
      );
    });

    testWidgets('a malformed address is refused before any request', (
      tester,
    ) async {
      await tester.pumpApp(const SignInScreen());
      await tester.enterText(find.byType(TextField), 'nope');
      await tester.tap(find.text('Continue with Email'));
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsOneWidget);
    });

    testWidgets('the code step signs in on the known code', (tester) async {
      final repository = AuthRepositoryFake();
      await tester.pumpApp(const SignInScreen(), authRepository: repository);

      await tester.enterText(find.byType(TextField), 'grace@example.com');
      await tester.tap(find.text('Continue with Email'));
      await tester.pumpAndSettle();
      expect(
        find.text('We sent a six-digit code to grace@example.com.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), '12ab');
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      expect(
        find.text('Enter the six-digit code from the email.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), '000000');
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();
      expect(
        find.text('That code is wrong or has expired. Request a new one.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), '123456');
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();
      expect(
        await repository.restoreSession(),
        AuthRepositoryFake.seedSession,
      );
    });

    testWidgets('use a different email goes back to the address', (
      tester,
    ) async {
      await tester.pumpApp(const SignInScreen());
      await tester.enterText(find.byType(TextField), 'grace@example.com');
      await tester.tap(find.text('Continue with Email'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use a Different Email'));
      await tester.pump();
      expect(find.text('Continue with Email'), findsOneWidget);
    });
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(const SignInScreen());
    await expectContentClearOfTopInsets(tester);
  });
}
