import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/feed/presentation/post_share_actions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/in_memory_persistence.dart';

const Size _phone = Size(393, 852);

/// A scaffold that mirrors the shell: on iOS the body extends behind the
/// floating tab bar, on Android the bar docks.
Future<void> _pumpHost(
  WidgetTester tester, {
  required void Function(BuildContext context) onShow,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  tester.view
    ..physicalSize = _phone
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light().copyWith(platform: platform),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        extendBody: platform == TargetPlatform.iOS,
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => onShow(context),
              child: const Text('show'),
            ),
          ),
        ),
        bottomNavigationBar: AppTabBar(active: AppTab.home, onSelect: (_) {}),
      ),
    ),
  );
}

Future<void> _show(WidgetTester tester) async {
  await tester.tap(find.text('show'));
  await tester.pump();
  // The enter animation finishes, then the dismiss timer starts.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('showAppToast', () {
    testWidgets('a toast without an action is gone after 4 s', (tester) async {
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(context, 'Link copied'),
      );
      await _show(tester);
      expect(find.text('Link copied'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 3400));
      expect(find.text('Link copied'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      expect(find.text('Link copied'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a toast with an action is gone after 6 s', (tester) async {
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(
          context,
          'Saved to your looks',
          kind: ToastKind.success,
          actionLabel: 'View',
          onAction: () {},
        ),
      );
      await _show(tester);
      expect(find.text('Saved to your looks'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 5400));
      expect(find.text('Saved to your looks'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(find.text('Saved to your looks'), findsNothing);
      expect(find.text('View'), findsNothing);
    });

    testWidgets('a swipe down dismisses it', (tester) async {
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(
          context,
          'Saved to your looks',
          actionLabel: 'View',
          onAction: () {},
        ),
      );
      await _show(tester);
      await tester.drag(find.byType(AppToast), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(find.text('Saved to your looks'), findsNothing);
    });

    testWidgets('a new toast replaces the one on screen', (tester) async {
      await _pumpHost(
        tester,
        onShow: (context) {
          showAppToast(context, 'First');
          showAppToast(context, 'Second');
        },
      );
      await _show(tester);
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
    });

    testWidgets('with a screen reader on, an action toast stays', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(
          context,
          'Saved to your looks',
          actionLabel: 'View',
          onAction: () {},
        ),
      );
      await _show(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Saved to your looks'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.text('Saved to your looks'), findsNothing);
    });

    testWidgets('with a screen reader on, a plain toast still leaves', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(context, 'Link copied'),
      );
      await _show(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Link copied'), findsNothing);
    });

    testWidgets('the iOS toast floats above the tab bar, 361 wide', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        platform: TargetPlatform.iOS,
        onShow: (context) => showAppToast(context, 'Link copied'),
      );
      await _show(tester);
      final toast = tester.getRect(find.byType(AppToast));
      final bar = tester.getRect(find.byType(AppTabBar));
      expect(toast.bottom, lessThanOrEqualTo(bar.top));
      expect(toast.width, 361);
      expect(toast.height, greaterThanOrEqualTo(48));
      expect(toast.center.dx, _phone.width / 2);
    });

    testWidgets('the Android toast sits above the docked bar', (tester) async {
      await _pumpHost(
        tester,
        onShow: (context) => showAppToast(context, 'Link copied'),
      );
      await _show(tester);
      final toast = tester.getRect(find.byType(AppToast));
      final bar = tester.getRect(find.byType(AppTabBar));
      expect(toast.bottom, lessThanOrEqualTo(bar.top));
    });
  });

  group('first-save toast', () {
    Future<GoRouter> pumpFeed(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view
        ..physicalSize = _phone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () =>
                      maybeShowFirstSaveToast(context, ref, wasSaved: false),
                  child: const Text('save'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) =>
                const Scaffold(body: Text('profile page')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            persistenceServiceProvider.overrideWith(
              (ref) => InMemoryPersistenceService(),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      return router;
    }

    testWidgets('appears, then is gone after 6 s', (tester) async {
      await pumpFeed(tester);
      await tester.tap(find.text('save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Saved to your looks'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 5400));
      expect(find.text('Saved to your looks'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(find.text('Saved to your looks'), findsNothing);
    });

    testWidgets('View opens the profile', (tester) async {
      await pumpFeed(tester);
      await tester.tap(find.text('save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.text('profile page'), findsOneWidget);
      expect(find.text('Saved to your looks'), findsNothing);
    });
  });
}
