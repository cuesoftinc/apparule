import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter/services.dart';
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
        testWidgets('renders the Figma copy, the three CTAs and legal links', (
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
          expect(find.text('Continue with Email'), findsOneWidget);
          expect(
            find.text(
              'By continuing, you agree to our Terms of service and Privacy '
              'policy.',
              findRichText: true,
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        });

        testWidgets('orders the buttons Apple, Google, Email', (tester) async {
          await tester.pumpApp(
            SignInScreen(platform: platform),
            themeMode: mode,
          );

          final apple = tester.getTopLeft(find.text('Continue with Apple')).dy;
          final google = tester
              .getTopLeft(find.text('Continue with Google'))
              .dy;
          final email = tester.getTopLeft(find.text('Continue with Email')).dy;
          expect(apple, lessThan(google));
          expect(google, lessThan(email));
          expect(email, greaterThan(apple));
          expect(email, greaterThan(google));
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

    testWidgets('Continue with Email opens the address step', (tester) async {
      await pumpBootedApp(tester);

      await tester.tap(find.text('Continue with Email'));
      await tester.pumpAndSettle();

      expect(find.byType(EmailRequestScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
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
      expect(find.text('Continue with Email'), findsNothing);
      await tester.pump();
    }

    testWidgets('Apple and Google off leaves only Email', (tester) async {
      await pumpWith(tester, AuthProviders.emailOnly);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Continue with Email'), findsOneWidget);
      expect(find.text('Sign-in is not available right now.'), findsNothing);
    });

    testWidgets('only Google on shows Google and Email', (tester) async {
      await pumpWith(
        tester,
        const AuthProviders(google: true, apple: false, email: true),
      );
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Email'), findsOneWidget);
    });

    testWidgets('no method at all says so and draws no button', (tester) async {
      await pumpWith(
        tester,
        const AuthProviders(google: false, apple: false, email: false),
      );
      expect(find.byType(ProviderAuthButton), findsNothing);
      expect(find.text('Continue with Email'), findsNothing);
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
