import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/throwing_auth_repository.dart';

void main() {
  for (final platform in AppPlatform.values) {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Email Code Request renders the Figma copy '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          EmailRequestScreen(platform: platform),
          themeMode: mode,
        );

        expect(find.text('Step 1 of 2'), findsOneWidget);
        expect(find.text('What’s Your Email?'), findsOneWidget);
        expect(
          find.text('We will send you a 6-digit code. No password needed.'),
          findsOneWidget,
        );
        expect(find.text('Email Address'), findsOneWidget);
        expect(find.text('you@example.com'), findsOneWidget);
        expect(
          find.text('We will email you a 6-digit code.'),
          findsOneWidget,
        );
        expect(find.text('Send Code'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a malformed address is refused before any request', (
    tester,
  ) async {
    await tester.pumpApp(const EmailRequestScreen());

    await tester.enterText(find.byType(TextField), 'nope');
    await tester.tap(find.text('Send Code'));
    await tester.pump();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    // Typing again clears the field error.
    await tester.enterText(find.byType(TextField), 'nope@');
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsNothing);
  });

  testWidgets('a valid address sends the code and opens the code step', (
    tester,
  ) async {
    await pumpBootedApp(tester);
    await tester.tap(find.text('Continue with Email'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), ' grace@example.com ');
    await tester.tap(find.text('Send Code'));
    await tester.pumpAndSettle();

    expect(find.byType(EmailCodeScreen), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ApparuleApp)),
    );
    expect(
      container.read(emailSignInDraftProvider)?.address,
      'grace@example.com',
    );
  });

  testWidgets('a refused request shows the notice and stays on the step', (
    tester,
  ) async {
    await tester.pumpApp(
      const EmailRequestScreen(),
      authRepository: ThrowingAuthRepository(
        const AuthException(AuthErrorCode.rateLimited),
      ),
    );

    await tester.enterText(find.byType(TextField), 'grace@example.com');
    await tester.tap(find.text('Send Code'));
    await tester.pump();

    expect(
      find.text('Too many tries. Wait a little and try again.'),
      findsOneWidget,
    );
    expect(find.byType(EmailRequestScreen), findsOneWidget);
  });

  testWidgets('the API refusing the address marks the field', (tester) async {
    await tester.pumpApp(
      const EmailRequestScreen(),
      authRepository: ThrowingAuthRepository(
        const AuthException(AuthErrorCode.invalidEmail),
      ),
    );

    await tester.enterText(find.byType(TextField), 'grace@example.com');
    await tester.tap(find.text('Send Code'));
    await tester.pump();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
  });

  testWidgets('Back returns to the Welcome screen', (tester) async {
    await pumpBootedApp(tester);
    await tester.tap(find.text('Continue with Email'));
    await tester.pumpAndSettle();

    final semantics = tester.ensureSemantics();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(EmailRequestScreen), findsNothing);
    semantics.dispose();
  });

  testWidgets('the send button is a real button', (tester) async {
    await tester.pumpApp(const EmailRequestScreen());
    expect(
      tester.widget<Button>(find.byType(Button)).onPressed,
      isNotNull,
    );
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(const EmailRequestScreen());
    await expectContentClearOfTopInsets(tester);
  });
}
