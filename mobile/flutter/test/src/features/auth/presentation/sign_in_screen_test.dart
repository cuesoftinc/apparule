import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/throwing_auth_repository.dart';

void main() {
  for (final platform in AppPlatform.values) {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      final tag = '${platform.name} ${mode.name}';

      group('Welcome ($tag)', () {
        testWidgets(
          'renders the copy, the buttons, the one field and legal links',
          (
            tester,
          ) async {
            await tester.pumpApp(
              SignInScreen(platform: platform),
              themeMode: mode,
            );

            expect(find.byType(BrandMark), findsOneWidget);
            expect(find.text('Made to Fit You'), findsOneWidget);
            expect(
              find.text(
                'Share two photos and get your measurements. Order from '
                'designers who sew to them, priced in any currency.',
              ),
              findsOneWidget,
            );
            expect(
              find.text('Fits You · Bust 36.5 in · Shoulder 15.0 in'),
              findsOneWidget,
            );
            expect(find.text('Continue with Apple'), findsOneWidget);
            expect(find.text('Continue with Google'), findsOneWidget);
            expect(find.text('or'), findsOneWidget);
            expect(find.text('Email or phone number'), findsOneWidget);
            expect(find.byType(TextField), findsOneWidget);
            expect(find.text('Continue'), findsOneWidget);
            expect(find.text('Continue with Email'), findsNothing);
            expect(find.text('Continue with Phone'), findsNothing);
            expect(
              find.text(
                'By continuing, you agree to our Terms of service and Privacy '
                'policy.',
                findRichText: true,
              ),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );

        testWidgets('orders Apple, Google, or, the field, Continue', (
          tester,
        ) async {
          await tester.pumpApp(
            SignInScreen(platform: platform),
            themeMode: mode,
          );

          double top(Finder finder) => tester.getTopLeft(finder).dy;
          final apple = top(find.text('Continue with Apple'));
          final google = top(find.text('Continue with Google'));
          final or = top(find.text('or'));
          final field = top(find.byType(TextField));
          final next = top(find.text('Continue'));
          expect(apple, lessThan(google));
          expect(google, lessThan(or));
          expect(or, lessThan(field));
          expect(field, lessThan(next));
        });

        testWidgets('the legal links open the Cuesoft policies', (
          tester,
        ) async {
          final launched = <String>[];
          // A phone's height: the links sit below the 600 px default fold.
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (call) async {
              if (call.method == 'launch') {
                launched.add((call.arguments as Map)['url'] as String);
              }
              return true;
            },
          );
          addTearDown(
            () =>
                tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                  const MethodChannel('plugins.flutter.io/url_launcher'),
                  null,
                ),
          );
          await tester.pumpApp(
            SignInScreen(platform: platform),
            themeMode: mode,
          );

          await tester.tapOnText(
            find.textRange.ofSubstring('Terms of service'),
          );
          await tester.pump();
          await tester.tapOnText(find.textRange.ofSubstring('Privacy policy'));
          await tester.pump();

          expect(launched, <String>[
            'https://terms.cuesoft.io/apparule/',
            'https://privacy.cuesoft.io/apparule/',
          ]);
        });
      });
    }
  }

  group('Welcome sign-in', () {
    testWidgets('Google triggers the repository sign-in', (tester) async {
      final repository = AuthRepositoryFake();
      await tester.pumpApp(const SignInScreen(), authRepository: repository);

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(await repository.restoreSession(), AuthRepositoryFake.seedSession);
    });

    testWidgets('Apple triggers the repository sign-in on Android too', (
      tester,
    ) async {
      final repository = AuthRepositoryFake();
      await tester.pumpApp(
        const SignInScreen(platform: AppPlatform.android),
        authRepository: repository,
      );

      expect(find.byType(ProviderAuthButton), findsNWidgets(2));
      await tester.tap(find.text('Continue with Apple'));
      await tester.pump();

      expect(await repository.restoreSession(), AuthRepositoryFake.seedSession);
    });

    testWidgets('a network failure renders the offline notice', (tester) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.network),
        ),
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(
        find.text('You’re offline — check your connection and try again.'),
        findsOneWidget,
      );
    });

    testWidgets('a disabled account renders its notice', (tester) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.userDisabled),
        ),
      );

      await tester.tap(find.text('Continue with Apple'));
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
          'We couldn’t confirm this is the Apparule app. '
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
        find.text('We can’t check this right now. Try again in a few minutes.'),
        findsOneWidget,
      );
    });

    testWidgets('a dismissed sheet leaves the screen unchanged', (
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

      expect(
        find.text('You’re offline — check your connection and try again.'),
        findsNothing,
      );
      expect(
        find.text('Something went wrong signing you in. Try again.'),
        findsNothing,
      );
    });
  });

  group('Welcome one field', () {
    Future<EmailCodeDraft?> continueWith(
      WidgetTester tester,
      String typed, {
      String? region,
    }) async {
      await pumpBootedApp(
        tester,
        overrides: <Override>[deviceRegionProvider.overrideWithValue(region)],
      );
      await tester.enterText(find.byType(TextField), typed);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      ).read(emailSignInDraftProvider);
    }

    testWidgets('an email sends the emailed code and names where it went', (
      tester,
    ) async {
      final draft = await continueWith(tester, ' grace@example.com ');

      expect(find.byType(EmailCodeScreen), findsOneWidget);
      expect(draft!.phone, isFalse);
      expect(draft.address, 'grace@example.com');
      expect(
        find.text('We sent a 6-digit code to grace@example.com.'),
        findsOneWidget,
      );
    });

    testWidgets('a number with a plus sends the texted code', (tester) async {
      final draft = await continueWith(tester, '+234 801 234 5678');

      expect(find.byType(EmailCodeScreen), findsOneWidget);
      expect(draft!.phone, isTrue);
      expect(draft.address, '+2348012345678');
      expect(
        find.text('We texted a 6-digit code to +2348012345678.'),
        findsOneWidget,
      );
    });

    testWidgets('a local number takes the device region', (tester) async {
      final draft = await continueWith(tester, '07911 123456', region: 'GB');

      expect(find.byType(EmailCodeScreen), findsOneWidget);
      expect(draft!.phone, isTrue);
      expect(draft.address, '+447911123456');
    });

    testWidgets('a local number with no device region asks for the country '
        'code', (tester) async {
      final draft = await continueWith(tester, '0801 234 5678');

      expect(draft, isNull);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(
        find.text('Enter your number with its country code, starting with +.'),
        findsOneWidget,
      );
    });

    for (final typed in <String>['', 'hello', '0801']) {
      testWidgets('"$typed" asks for an email or a phone number', (
        tester,
      ) async {
        final draft = await continueWith(tester, typed);

        expect(draft, isNull);
        expect(find.byType(EmailCodeScreen), findsNothing);
        expect(find.text('Enter an email or a phone number.'), findsOneWidget);
      });
    }

    testWidgets('a broken email is refused before any request', (tester) async {
      final draft = await continueWith(tester, 'nope@');

      expect(draft, isNull);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      // Typing again clears the field error.
      await tester.enterText(find.byType(TextField), 'nope@x');
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsNothing);
    });

    testWidgets('the field asks the keyboard and autofill for both kinds', (
      tester,
    ) async {
      await tester.pumpApp(const SignInScreen());

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.keyboardType, TextInputType.emailAddress);
      expect(
        field.autofillHints,
        containsAll(<String>[
          AutofillHints.email,
          AutofillHints.telephoneNumber,
        ]),
      );
    });

    testWidgets('a refused request shows the notice and stays', (tester) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.rateLimited),
        ),
      );

      await tester.enterText(find.byType(TextField), 'grace@example.com');
      await tester.tap(find.text('Continue'));
      await tester.pump();

      expect(
        find.text('Too many tries. Wait a little and try again.'),
        findsOneWidget,
      );
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('the API refusing the address marks the field', (tester) async {
      await tester.pumpApp(
        const SignInScreen(),
        authRepository: ThrowingAuthRepository(
          const AuthException(AuthErrorCode.invalidEmail),
        ),
      );

      await tester.enterText(find.byType(TextField), 'grace@example.com');
      await tester.tap(find.text('Continue'));
      await tester.pump();

      expect(find.text('Enter a valid email address.'), findsOneWidget);
    });

    testWidgets('where texted codes are off a number is refused as not an '
        'email', (tester) async {
      await pumpBootedApp(
        tester,
        overrides: <Override>[
          authProvidersProvider.overrideWith(
            (ref) async => AuthProviders.emailOnly,
          ),
        ],
      );
      await tester.enterText(find.byType(TextField), '+2348012345678');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.byType(EmailCodeScreen), findsNothing);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
    });
  });

  group('Welcome layout', () {
    for (final size in const <Size>[
      Size(320, 480),
      Size(375, 667),
      Size(402, 874),
      Size(744, 1133),
    ]) {
      for (final scale in const <double>[1, 1.6]) {
        testWidgets('fits ${size.width.toInt()}x${size.height.toInt()} at '
            'text scale $scale', (tester) async {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await tester.pumpApp(const SignInScreen());

          expect(tester.takeException(), isNull);
          // The last control stays reachable: it scrolls into view.
          final legal = find.textContaining(
            'By continuing',
            findRichText: true,
          );
          await tester.ensureVisible(legal);
          await tester.pump();
          expect(tester.takeException(), isNull);
          final bottom = tester.getBottomLeft(legal).dy;
          expect(bottom, lessThanOrEqualTo(size.height));
        });
      }
    }
  });

  group('providers the server has not configured stay hidden', () {
    Future<void> pumpWith(WidgetTester tester, AuthProviders providers) async {
      await tester.pumpApp(
        const SignInScreen(),
        overrides: <Override>[
          authProvidersProvider.overrideWith((ref) async => providers),
        ],
      );
      // The server's answer lands a frame after the first build.
      expect(find.byType(TextField), findsNothing);
      await tester.pump();
    }

    testWidgets('Apple and Google off leaves only the field, with no "or"', (
      tester,
    ) async {
      await pumpWith(tester, AuthProviders.emailOnly);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('or'), findsNothing);
      expect(find.text('Email address'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Sign-in is not available right now.'), findsNothing);
    });

    testWidgets('only Google on shows Google, "or" and the field', (
      tester,
    ) async {
      await pumpWith(
        tester,
        const AuthProviders(google: true, apple: false, email: true),
      );
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('or'), findsOneWidget);
      expect(find.text('Email address'), findsOneWidget);
    });

    testWidgets('a server that texts codes names both kinds in the field', (
      tester,
    ) async {
      await pumpWith(
        tester,
        const AuthProviders(
          google: false,
          apple: false,
          email: true,
          phone: true,
        ),
      );
      expect(find.text('Email or phone number'), findsOneWidget);
    });

    testWidgets('no method at all says so and draws no button', (tester) async {
      await pumpWith(
        tester,
        const AuthProviders(google: false, apple: false, email: false),
      );
      expect(find.byType(ProviderAuthButton), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Continue'), findsNothing);
      expect(find.text('Sign-in is not available right now.'), findsOneWidget);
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
