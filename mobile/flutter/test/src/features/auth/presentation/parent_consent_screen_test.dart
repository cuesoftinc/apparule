import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_app.dart';

/// Parent Approval for a 13 to 17 account: the held screen (waiting, declined
/// or expired: Help, Log Out and Delete Account, no way back into the app),
/// and the Settings page once approved, in the detail pane on an expanded
/// window like its siblings. A decline locks a new link to that parent.
void main() {
  final pinned = DateTime.utc(2026, 12, 7, 12);

  test('a day reads as the email and the web write it, in UTC', () {
    expect(consentDay(DateTime.utc(2026, 12, 8, 9)), '8 December 2026');
    expect(consentDay(DateTime.utc(2026, 12, 13, 23, 30)), '13 December 2026');
    expect(
      consentDay(DateTime.parse('2026-12-14T00:30:00+01:00')),
      '13 December 2026',
    );
  });

  Future<AgeConsentRepositoryFake> pump(
    WidgetTester tester,
    Widget screen, {
    String? parent = 'mum@example.com',
    bool approve = false,
    bool decline = false,
    ThemeMode themeMode = ThemeMode.light,
    Size size = const Size(390, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      screen,
      themeMode: themeMode,
      profileRepository: ProfileRepositoryFake(now: () => pinned),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(screen.runtimeType).first),
    );
    final repository =
        container.read(
              ageConsentRepositoryProvider,
            )
            as AgeConsentRepositoryFake;
    if (parent != null) {
      await tester.runAsync(
        () => repository.requestParentConsent(parent, parentName: 'Ada Mum'),
      );
    }
    if (approve || decline) repository.approve(declined: decline);
    container.invalidate(parentConsentStatusProvider);
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('an approved teen has the Parent Approval row and no banner', (
    tester,
  ) async {
    await pump(tester, const SettingsScreen(), approve: true);

    expect(find.text('Parent Approval'), findsWidgets);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.byType(AppBanner), findsNothing);
  });

  testWidgets('an adult has no Parent Approval row', (tester) async {
    await pump(tester, const SettingsScreen(), parent: null);

    expect(find.text('Parent Approval'), findsNothing);
    expect(find.byType(AppBanner), findsNothing);
  });

  testWidgets('on a phone the row pushes the Settings route', (tester) async {
    await pump(tester, const SettingsScreen(), approve: true);
    final pushed = <String>[];
    final router = GoRouter(
      initialLocation: '/settings',
      routes: <RouteBase>[
        GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(
          path: '/settings/parent-approval',
          builder: (_, state) {
            pushed.add(state.uri.path);
            return const ParentConsentScreen();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpApp(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen).first),
    );
    final repository =
        container.read(
              ageConsentRepositoryProvider,
            )
            as AgeConsentRepositoryFake;
    await tester.runAsync(
      () => repository.requestParentConsent(
        'mum@example.com',
        parentName: 'Ada Mum',
      ),
    );
    repository.approve();
    container.invalidate(parentConsentStatusProvider);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approved'));
    await tester.pumpAndSettle();

    expect(pushed, <String>[const ParentApprovalRoute().location]);
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.text('Sent To'), findsOneWidget);
  });

  testWidgets('on a landscape iPad the row opens the detail pane', (
    tester,
  ) async {
    await pump(
      tester,
      const SettingsScreen(),
      approve: true,
      size: const Size(1194, 834),
    );
    expect(find.byType(SettingsSplit), findsOneWidget);
    await tester.tap(find.text('Approved'));
    await tester.pumpAndSettle();

    // The page sits beside the list, which stays on screen.
    expect(find.byType(SettingsSplit), findsOneWidget);
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.text('Edit Profile'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ParentConsentScreen)).dx,
      greaterThanOrEqualTo(389),
    );
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a held teen sends a new link (${mode.name})', (tester) async {
      final repository = await pump(
        tester,
        const ParentConsentScreen(held: true),
        themeMode: mode,
      );

      expect(
        find.text(
          'Your parent or guardian has not approved your account yet. '
          'You can use Apparule once they do.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('look around'), findsNothing);
      for (final row in <String>[
        'Contact Support',
        'Terms of Service',
        'Privacy Policy',
        'Log Out',
        'Delete Account',
      ]) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
      await tester.enterText(find.byType(EditableText).last, 'dad@example.com');
      await tester.tap(find.widgetWithText(Button, 'Send New Link'));
      await tester.pumpAndSettle();

      expect(repository.parentRequests.last, 'dad@example.com');
      expect(find.text('Link sent to dad@example.com'), findsOneWidget);
    });
  }

  testWidgets('a held teen sees the parent name, and a new link sends the name '
      'with the address', (tester) async {
    final repository = await pump(
      tester,
      const ParentConsentScreen(held: true),
    );

    expect(find.textContaining('Ada Mum'), findsWidgets);
    final name = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(name.controller.text, 'Ada Mum');
    await tester.enterText(find.byType(EditableText).first, 'Dad Ade');
    await tester.enterText(find.byType(EditableText).last, 'dad@example.com');
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(repository.parentRequests.last, 'dad@example.com');
    expect(repository.parentNames.last, 'Dad Ade');
  });

  testWidgets('a new link needs the parent name', (tester) async {
    final repository = await pump(
      tester,
      const ParentConsentScreen(held: true),
    );
    await tester.enterText(find.byType(EditableText).first, 'A');
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(find.text('Enter at least 2 characters.'), findsOneWidget);
    expect(repository.parentRequests, <String>['mum@example.com']);
  });

  testWidgets('the Settings page has no hold rows', (tester) async {
    await pump(tester, const ParentConsentScreen(), approve: true);

    expect(find.text('Log Out'), findsNothing);
    expect(find.text('Delete Account'), findsNothing);
  });

  testWidgets('a malformed address is caught before sending', (tester) async {
    final repository = await pump(
      tester,
      const ParentConsentScreen(held: true),
    );
    await tester.enterText(find.byType(EditableText).last, 'not an email');
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(repository.parentRequests, <String>['mum@example.com']);
  });

  testWidgets('after a decline only that parent can be asked again', (
    tester,
  ) async {
    final repository = await pump(
      tester,
      const ParentConsentScreen(held: true),
      decline: true,
    );

    expect(
      find.text(
        'Your parent or guardian declined your account. You can ask them '
        'again.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Only the parent or guardian who declined can be asked again. To ask '
        'someone else, contact support.',
      ),
      findsOneWidget,
    );
    final field = tester.widget<EditableText>(
      find.byType(EditableText).last,
    );
    expect(field.readOnly, isTrue);
    expect(field.controller.text, 'mum@example.com');
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(repository.parentRequests, <String>[
      'mum@example.com',
      'mum@example.com',
    ]);
    expect(find.text('Link sent to mum@example.com'), findsOneWidget);
  });

  testWidgets('the daily limit says so', (tester) async {
    final repository = await pump(
      tester,
      const ParentConsentScreen(held: true),
    );
    repository.refuseWith = RateLimitedError(
      'Too many links sent today. Try again tomorrow',
      reason: 'parent_consent_daily_limit',
    );
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(
      find.text('Too many links sent today. Try again tomorrow.'),
      findsOneWidget,
    );
    expect(find.textContaining('Wait a few minutes'), findsNothing);
  });

  testWidgets('an approved teen has nothing to send', (tester) async {
    await pump(tester, const ParentConsentScreen(), approve: true);

    expect(
      find.text('Your parent or guardian approved your account.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(Button, 'Send New Link'), findsNothing);
  });
}
