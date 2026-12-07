import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_app.dart';

/// Settings · Parent Approval for a 13 to 17 account: Settings says it waits
/// and why; the page shows where the link went and sends a new one until a
/// parent or guardian approves.
void main() {
  final pinned = DateTime.utc(2026, 12, 7, 12);

  Future<AgeConsentRepositoryFake> pump(
    WidgetTester tester,
    Widget screen, {
    String? parent = 'mum@example.com',
    bool approve = false,
    bool decline = false,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      screen,
      themeMode: themeMode,
      profileRepository: ProfileRepositoryFake(now: () => pinned),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(screen.runtimeType)),
    );
    final repository =
        container.read(ageConsentRepositoryProvider)
            as AgeConsentRepositoryFake;
    if (parent != null) {
      await tester.runAsync(() => repository.requestParentConsent(parent));
    }
    if (approve || decline) repository.approve(declined: decline);
    container.invalidate(parentConsentStatusProvider);
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('Settings shows the wait and the Parent Approval row', (
    tester,
  ) async {
    await pump(tester, const SettingsScreen());

    expect(
      find.text('Your parent or guardian needs to approve your account first.'),
      findsOneWidget,
    );
    expect(find.text('Parent Approval'), findsWidgets);
    expect(find.text('Waiting'), findsOneWidget);
  });

  testWidgets('an adult has no Parent Approval row', (tester) async {
    await pump(tester, const SettingsScreen(), parent: null);

    expect(find.text('Parent Approval'), findsNothing);
    expect(find.byType(AppBanner), findsNothing);
  });

  testWidgets('an approved teen sees Approved and no banner', (tester) async {
    await pump(tester, const SettingsScreen(), approve: true);

    expect(find.text('Approved'), findsOneWidget);
    expect(find.byType(AppBanner), findsNothing);
  });

  testWidgets('the row opens the page', (tester) async {
    await pump(tester, const SettingsScreen());
    await tester.tap(find.text('Waiting'));
    await tester.pumpAndSettle();

    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.text('Sent To'), findsOneWidget);
    expect(find.text('mum@example.com'), findsWidgets);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a waiting teen sends a new link (${mode.name})', (
      tester,
    ) async {
      final repository = await pump(
        tester,
        const ParentConsentScreen(),
        themeMode: mode,
      );

      expect(
        find.textContaining('you can look around but cannot post'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(EditableText), 'dad@example.com');
      await tester.tap(find.widgetWithText(Button, 'Send New Link'));
      await tester.pumpAndSettle();

      expect(repository.parentRequests.last, 'dad@example.com');
      expect(find.text('Link sent to dad@example.com'), findsOneWidget);
    });
  }

  testWidgets('a malformed address is caught before sending', (tester) async {
    final repository = await pump(tester, const ParentConsentScreen());
    await tester.enterText(find.byType(EditableText), 'not an email');
    await tester.tap(find.widgetWithText(Button, 'Send New Link'));
    await tester.pumpAndSettle();

    expect(repository.parentRequests, <String>['mum@example.com']);
  });

  testWidgets('a declined teen can ask again', (tester) async {
    await pump(tester, const ParentConsentScreen(), decline: true);

    expect(
      find.text(
        'Your parent or guardian declined your account. You can still look '
        'around, or ask them again.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(Button, 'Send New Link'), findsOneWidget);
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
