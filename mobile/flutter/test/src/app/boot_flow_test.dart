import 'dart:async';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/splash_mark.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/in_memory_persistence.dart';
import '../../helpers/reduced_motion.dart';
import '../adaptive/adaptive_helpers.dart';

/// The cold-start contract: splash →
/// session-restore gate → C1 when no session / straight into the tab
/// shell when one persisted; the fake persists its session through the
/// same seam the real flow uses, so sign-in survives relaunch and
/// sign-out purges it — web TEST_MODE parity.
void main() {
  group('cold start', () {
    testWidgets(
      'a launch past the onboarding restores nothing and lands on C1 — with '
      'the boot frame, never a tab-shell or C1 flash, while restoring',
      (tester) async {
        final persistence = InMemoryPersistenceService();
        await pumpBootedApp(
          tester,
          persistenceService: persistence,
          settle: false,
        );

        // First frame: the restore gate — no router surface yet.
        expect(find.byType(BootScreen), findsOneWidget);
        expect(find.byType(SignInScreen), findsNothing);
        expect(find.byType(AppShell), findsNothing);

        await tester.pumpAndSettle();

        expect(find.byType(SignInScreen), findsOneWidget);
        expect(find.byType(BootScreen), findsNothing);
      },
    );

    testWidgets('a persisted session restores straight into the tab shell', (
      tester,
    ) async {
      final persistence = InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken;

      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{},
      );

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });
  });

  group('session persistence', () {
    testWidgets('sign-in persists the session marker; the next launch '
        'restores it without C1', (tester) async {
      final persistence = InMemoryPersistenceService();

      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{},
      );
      expect(find.byType(SignInScreen), findsOneWidget);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(persistence.sessionToken, AuthRepositoryFake.fakeSessionToken);

      // "Relaunch": a fresh app over the SAME persistence.
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{},
      );

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('sign-out purges the persisted session and lands on C1 — '
        'the next launch boots signed out', (tester) async {
      useWindow(tester, const Size(393, 852));
      final persistence = InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken;

      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
        preferences: <String, Object>{},
      );
      expect(find.byType(HomeScreen), findsOneWidget);

      // The Settings root holds Log Out (the one sign-out affordance).
      routerOf(tester).go('/settings');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Log Out'), 300);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      // Log Out asks first: the confirm is the sheet's own Log Out.
      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.text('Log Out').last);
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(persistence.sessionToken, isNull);

      // "Relaunch": still signed out.
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        persistenceService: persistence,
      );
      expect(find.byType(SignInScreen), findsOneWidget);
    });
  });

  group('splash hand-over', () {
    testWidgets('holds the splash for the whole animation after a fast '
        'restore, then fades the router in over it in 200 ms', (tester) async {
      await pumpBootedApp(tester, settle: false);

      await tester.pump(kSplashSettled - const Duration(milliseconds: 100));
      expect(find.byType(BootScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason: 'the restore landed, so no spinner past 300 ms',
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(kSplashHandOver ~/ 2);
      expect(find.byType(BootScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(BootScreen), findsNothing);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('Reduce Motion cuts to the router with no hold', (
      tester,
    ) async {
      disableTestAnimations(tester);
      await pumpBootedApp(tester, settle: false);
      await tester.pump();
      await tester.pump();

      expect(find.byType(BootScreen), findsNothing);
      expect(find.byType(SignInScreen), findsOneWidget);
    });
  });

  group('boot frame', () {
    testWidgets('shows the logo alone, never a spinner, while the restore '
        'is still pending', (tester) async {
      final gate = _PendingRestoreAuthRepository();
      await pumpBootedApp(tester, authRepository: gate, settle: false);

      expect(find.byType(BootScreen), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(BootScreen), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      gate.complete(null);
      await tester.pumpAndSettle();

      expect(find.byType(BootScreen), findsNothing);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('a slow restore that resolves signed-in mounts the shell '
        'without ever showing C1', (tester) async {
      final gate = _PendingRestoreAuthRepository();
      await pumpBootedApp(
        tester,
        authRepository: gate,
        preferences: <String, Object>{},
        settle: false,
      );

      expect(find.byType(BootScreen), findsOneWidget);

      gate.complete(AuthRepositoryFake.seedSession);
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });
  });
}

/// A restore that stays pending until the test releases it — the seam for
/// asserting the boot frame's states while the gate is genuinely open.
class _PendingRestoreAuthRepository implements AuthRepository {
  final Completer<AuthSession?> _restore = Completer<AuthSession?>();

  void complete(AuthSession? session) => _restore.complete(session);

  @override
  Future<AuthSession?> restoreSession() => _restore.future;

  @override
  Future<AuthSession> signInWithGoogle() async =>
      AuthRepositoryFake.seedSession;

  @override
  Future<AuthSession> signInWithApple() async => AuthRepositoryFake.seedSession;

  @override
  Future<EmailCodeSent> requestEmailCode(String email) async =>
      const EmailCodeSent(
        expiresIn: Duration(minutes: 10),
        resendAfter: Duration(seconds: 30),
      );

  @override
  Future<AuthSession> verifyEmailCode(String email, String code) async =>
      AuthRepositoryFake.seedSession;

  @override
  Future<EmailCodeSent> requestPhoneCode(String phone) =>
      requestEmailCode(phone);

  @override
  Future<AuthSession> verifyPhoneCode(String phone, String code) =>
      verifyEmailCode(phone, code);

  @override
  Future<void> signOut() async {}

  @override
  Stream<AuthSession?> sessionChanges() => const Stream<AuthSession?>.empty();
}
