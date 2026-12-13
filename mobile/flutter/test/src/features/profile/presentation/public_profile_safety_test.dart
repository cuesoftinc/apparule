import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/reduced_motion.dart';

/// Another account's profile carries Report Profile and Block in its more
/// menu (Apple 1.2, Play user-generated content); one's own carries neither.
void main() {
  late SafetyRepositoryFake safety;
  late GoRouter router;

  Future<void> pump(WidgetTester tester, String username) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(393, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    safety = SafetyRepositoryFake();
    router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(body: Text('HOME')),
          routes: <RouteBase>[
            GoRoute(
              path: 'profile/:username',
              builder: (context, state) => PublicProfileScreen(
                username: state.pathParameters['username']!,
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: appProviderRetry,
        overrides: fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
          postRepository: PostRepositoryFake(),
          safetyRepository: safety,
        ),
        child: MaterialApp.router(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/');
    await tester.pumpAndSettle();
    unawaitedPush(router, '/profile/$username');
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('More').first);
    await tester.pumpAndSettle();
  }

  testWidgets('Report Profile files an account report and offers Block', (
    tester,
  ) async {
    await pump(tester, 'maisonadaora');
    await openMenu(tester);
    expect(find.text('Report Profile'), findsOneWidget);
    expect(find.text('Block @maisonadaora'), findsOneWidget);

    await tester.tap(find.text('Report Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Submit Report'));
    await tester.pumpAndSettle();

    final filed = safety.filedReports.single.subject;
    expect(filed.kind, ReportSubjectKind.account);
    expect(filed.id, 'maisonadaora');
    expect(find.text('Block Maison Adaora'), findsOneWidget);
  });

  testWidgets('Block confirms, blocks the account and leaves the profile', (
    tester,
  ) async {
    await pump(tester, 'maisonadaora');
    await openMenu(tester);
    await tester.tap(find.text('Block @maisonadaora'));
    await tester.pumpAndSettle();

    expect(find.text('Block Maison Adaora?'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Block Maison Adaora'));
    await tester.pumpAndSettle();

    expect(await safety.isBlocked('maisonadaora'), isTrue);
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('You blocked @maisonadaora'), findsOneWidget);
  });

  testWidgets('Report then Block ends exactly like Block: the toast, and the '
      'profile leaves', (tester) async {
    await pump(tester, 'maisonadaora');
    await openMenu(tester);
    await tester.tap(find.text('Report Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Submit Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block Maison Adaora'));
    await tester.pumpAndSettle();
    expect(find.text('Block Maison Adaora?'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Block Maison Adaora'));
    await tester.pumpAndSettle();

    expect(await safety.isBlocked('maisonadaora'), isTrue);
    expect(find.text('You blocked @maisonadaora'), findsOneWidget);
    expect(find.text('HOME'), findsOneWidget);
    // The staff signal names the report's subject as where the block came
    // from.
    final from = safety.blockSources.single.from!;
    expect(from.kind, ReportSubjectKind.account);
    expect(from.id, 'maisonadaora');
  });

  testWidgets('Cancel on Block Confirm blocks nobody', (tester) async {
    await pump(tester, 'maisonadaora');
    await openMenu(tester);
    await tester.tap(find.text('Block @maisonadaora'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Cancel'));
    await tester.pumpAndSettle();

    expect(await safety.isBlocked('maisonadaora'), isFalse);
    expect(find.text('@maisonadaora'), findsWidgets);
  });

  testWidgets('your own profile has no Report or Block', (tester) async {
    await pump(tester, 'temi.adeyemi');
    await openMenu(tester);
    expect(find.text('Report Profile'), findsNothing);
    expect(find.textContaining('Block @'), findsNothing);
  });
}

void unawaitedPush(GoRouter router, String location) {
  // The push future resolves only when the route pops.
  // ignore: discarded_futures
  router.push<void>(location);
}
