import 'dart:ui' show Size;

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/reduced_motion.dart';
import 'src/adaptive/adaptive_helpers.dart';

void main() {
  testWidgets('boot smoke: the app builds to the five-tab shell over fakes', (
    tester,
  ) async {
    // The tab bar is the phone shell; a wider window gets the rail.
    useWindow(tester, const Size(393, 852));
    disableTestAnimations(tester);
    // The composition uses the REAL PersistenceService; SharedPreferences
    // has no platform plugin in widget tests (an unmocked read hangs the
    // seed-fake engagement overlay), so the store is mocked: the seeded
    // account has answered the age question, like any restored session.
    SharedPreferences.setMockInitialValues(<String, Object>{
      AgeConsentRepositoryFake.doneKeyFor(AuthRepositoryFake.seedSession.uid):
          true,
    });
    // Mirrors main_dev.dart's composition (bootstrap itself calls runApp,
    // so the test pumps the identical ProviderScope by hand) — seeded
    // signed in as the §6 test user, the restored-session boot path.
    await tester.pumpWidget(
      ProviderScope(
        retry: appProviderRetry,
        overrides: fakeRepositoryOverrides(
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
        ),
        child: const ApparuleApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(AppTabBar), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
