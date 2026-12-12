import 'dart:async';

import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/boot_app.dart';

/// A consent read the test controls: pending until [answer], or failing.
class _SlowConsent extends AgeConsentRepositoryFake {
  _SlowConsent({this.fail = false});

  final bool fail;
  final Completer<ParentConsentStatus?> _answer =
      Completer<ParentConsentStatus?>();
  int reads = 0;

  void answer(ParentConsentStatus? status) => _answer.complete(status);

  @override
  Future<ParentConsentStatus?> parentConsent() {
    reads++;
    if (fail) {
      return Future<ParentConsentStatus?>.error(
        ApiFailure('offline', status: 0, code: 'network'),
      );
    }
    return _answer.future;
  }
}

final _waiting = ParentConsentStatus(
  state: ParentConsentState.pending,
  parentEmail: 'mum@example.com',
  sentAt: DateTime.utc(2026, 12, 7, 10),
  expiresAt: DateTime.utc(2026, 12, 14, 10),
);

/// The hold fails closed: while a cold start has not read the account's
/// parent approval, or cannot (offline), the app is never shown to it,
/// unless this device last read that same account as needing no approval.
void main() {
  Future<void> boot(
    WidgetTester tester,
    _SlowConsent consent, {
    Map<String, Object> preferences = const <String, Object>{},
  }) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      settle: false,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      preferences: <String, Object>{
        'age_consent_done': true,
        ...preferences,
      },
      ageConsentRepository: consent,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('while the approval loads, the app is not shown', (tester) async {
    final consent = _SlowConsent();
    await boot(tester, consent);

    expect(consent.reads, greaterThan(0));
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(BootScreen), findsOneWidget);

    consent.answer(_waiting);
    await tester.pumpAndSettle();
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('offline, an account not cleared here is held', (tester) async {
    await boot(tester, _SlowConsent(fail: true));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.text('Log Out'), findsWidgets);
  });

  testWidgets('offline, the account this device cleared goes in', (
    tester,
  ) async {
    await boot(
      tester,
      _SlowConsent(fail: true),
      preferences: <String, Object>{
        'parent_consent_cleared_uid': AuthRepositoryFake.seedSession.uid,
      },
    );
    await tester.pumpAndSettle();

    expect(find.byType(ParentConsentScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a cleared account on this device does not clear another', (
    tester,
  ) async {
    await boot(
      tester,
      _SlowConsent(fail: true),
      preferences: <String, Object>{'parent_consent_cleared_uid': 'other-uid'},
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(ParentConsentScreen), findsOneWidget);
  });

  testWidgets('an adult read once is remembered as cleared', (tester) async {
    final consent = _SlowConsent();
    await boot(tester, consent);
    consent.answer(null);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    final cleared = await tester.runAsync(
      () async => (await SharedPreferences.getInstance()).getString(
        'parent_consent_cleared_uid',
      ),
    );
    expect(cleared, AuthRepositoryFake.seedSession.uid);
  });

  testWidgets('a new sign-in waits on its first read, not on Parent Approval', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final consent = _SlowConsent();
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      ageConsentRepository: consent,
    );

    await tester.tap(find.text('Continue with Google'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(consent.reads, greaterThan(0));
    expect(find.byType(ParentConsentScreen), findsNothing);
    expect(find.byType(HomeScreen), findsNothing);

    consent.answer(null);
    await tester.pumpAndSettle();
    expect(find.byType(ParentConsentScreen), findsNothing);
  });
}
