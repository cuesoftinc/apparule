import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/pump_app.dart';

void main() {
  testWidgets('a number without its country code is refused before a request', (
    tester,
  ) async {
    await tester.pumpApp(const EmailRequestScreen(phone: true));

    expect(find.text('What’s Your Number?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '08012345678');
    await tester.tap(find.text('Send Code'));
    await tester.pump();

    expect(
      find.text(
        'Enter your number with its country code, like +2348012345678.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a number gets a code, the code step counts down to a resend', (
    tester,
  ) async {
    await pumpBootedApp(
      tester,
      overrides: [
        authProvidersProvider.overrideWith(
          (ref) => const AuthProviders(
            google: false,
            apple: false,
            email: false,
            phone: true,
          ),
        ),
      ],
    );
    await tester.tap(find.text('Continue with Phone'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '+234 801 234 5678');
    await tester.tap(find.text('Send Code'));
    await tester.pumpAndSettle();

    expect(find.byType(EmailCodeScreen), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EmailCodeScreen)),
    );
    final draft = container.read(emailSignInDraftProvider)!;
    expect(draft.phone, isTrue);
    expect(draft.address, '+234 801 234 5678');
    expect(
      find.text('We texted a 6-digit code to +234 801 234 5678.'),
      findsOneWidget,
    );
    expect(find.textContaining('Resend in'), findsOneWidget);
  });
}
