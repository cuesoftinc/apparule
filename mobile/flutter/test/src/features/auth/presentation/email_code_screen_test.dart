import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/throwing_auth_repository.dart';

class _SeededDraft extends EmailSignInDraft {
  @override
  EmailCodeDraft? build() => const EmailCodeDraft(
    address: 'grace@example.com',
    sent: EmailCodeSent(
      expiresIn: Duration(minutes: 10),
      resendAfter: Duration(seconds: 30),
    ),
  );
}

final List<Override> _seeded = <Override>[
  emailSignInDraftProvider.overrideWith(_SeededDraft.new),
];

Future<void> _bootToCodeStep(
  WidgetTester tester, {
  AuthRepositoryFake? repository,
}) async {
  // A first sign-in: the account has not answered the age question.
  await pumpBootedApp(
    tester,
    authRepository: repository,
    preferences: <String, Object>{
      AgeConsentRepositoryFake.doneKeyFor(AuthRepositoryFake.seedSession.uid):
          false,
    },
  );
  await tester.tap(find.text('Continue with Email'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'grace@example.com');
  await tester.tap(find.text('Send Code'));
  await tester.pumpAndSettle();
}

bool _verifyEnabled(WidgetTester tester) => tester
    .widgetList<Button>(find.byType(Button))
    .any((b) => b.onPressed != null);

void main() {
  for (final platform in AppPlatform.values) {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Email Code Entry renders the Figma copy '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          EmailCodeScreen(platform: platform),
          overrides: _seeded,
          themeMode: mode,
        );

        expect(find.text('Step 2 of 2'), findsOneWidget);
        expect(find.text('Enter Your Code'), findsOneWidget);
        expect(
          find.text('We sent a 6-digit code to grace@example.com.'),
          findsOneWidget,
        );
        expect(find.text('Verification Code'), findsOneWidget);
        expect(
          find.text('Check your spam folder if it does not arrive.'),
          findsOneWidget,
        );
        expect(find.text('Didn’t get a code?'), findsOneWidget);
        expect(find.text('Resend in 0:30'), findsOneWidget);
        expect(find.text('Verify Code'), findsOneWidget);
        expect(_verifyEnabled(tester), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Email Code Error renders the red state '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          EmailCodeScreen(platform: platform),
          overrides: _seeded,
          authRepository: AuthRepositoryFake(),
          themeMode: mode,
        );

        await tester.enterText(find.byType(TextField), '000000');
        await tester.pump();
        await tester.tap(find.text('Verify Code'));
        await tester.pump();
        await tester.pump();

        expect(
          find.text('That code is not right. Check your email and try again.'),
          findsOneWidget,
        );
        expect(
          find.text('Check your spam folder if it does not arrive.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the resend countdown ticks, ends, and Resend Code restarts it', (
    tester,
  ) async {
    await tester.pumpApp(const EmailCodeScreen(), overrides: _seeded);
    expect(find.text('Resend in 0:30'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Resend in 0:29'), findsOneWidget);

    await tester.pump(const Duration(seconds: 29));
    expect(find.textContaining('Resend in'), findsNothing);
    expect(find.text('Resend Code'), findsOneWidget);

    await tester.tap(find.text('Resend Code'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Resend in 0:30'), findsOneWidget);
  });

  testWidgets('Verify Code enables at six digits only', (tester) async {
    await tester.pumpApp(const EmailCodeScreen(), overrides: _seeded);

    await tester.enterText(find.byType(TextField), '12345');
    await tester.pump();
    expect(_verifyEnabled(tester), isFalse);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    expect(_verifyEnabled(tester), isTrue);
  });

  testWidgets('a wrong code shows the error and editing clears it', (
    tester,
  ) async {
    await _bootToCodeStep(tester);

    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();
    expect(
      find.text('That code is not right. Check your email and try again.'),
      findsOneWidget,
    );
    expect(find.byType(EmailCodeScreen), findsOneWidget);

    await tester.enterText(find.byType(TextField), '00000');
    await tester.pump();
    expect(
      find.text('That code is not right. Check your email and try again.'),
      findsNothing,
    );
  });

  testWidgets('another failure shows the notice, not the code error', (
    tester,
  ) async {
    await tester.pumpApp(
      const EmailCodeScreen(),
      overrides: _seeded,
      authRepository: ThrowingAuthRepository(
        const AuthException(AuthErrorCode.network),
      ),
    );

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pump();
    await tester.pump();

    expect(
      find.text('You’re offline — check your connection and try again.'),
      findsOneWidget,
    );
    expect(
      find.text('That code is not right. Check your email and try again.'),
      findsNothing,
    );
  });

  testWidgets('the known code signs in and a first sign-in meets the age '
      'step', (tester) async {
    await _bootToCodeStep(tester);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();

    expect(find.byType(AgeConsentScreen), findsOneWidget);
    expect(find.byType(EmailCodeScreen), findsNothing);
  });

  testWidgets('Back returns to the address step', (tester) async {
    await _bootToCodeStep(tester);

    final semantics = tester.ensureSemantics();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(EmailRequestScreen), findsOneWidget);
    expect(find.byType(EmailCodeScreen), findsNothing);
    semantics.dispose();
  });

  testWidgets('a code step with no request behind it starts over', (
    tester,
  ) async {
    await pumpBootedApp(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SignInScreen)),
    );
    expect(container.read(emailSignInDraftProvider), isNull);

    GoRouter.of(tester.element(find.byType(SignInScreen))).go('/signin/code');
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(EmailCodeScreen), findsNothing);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(const EmailCodeScreen(), overrides: _seeded);
    await expectContentClearOfTopInsets(tester);
  });
}
