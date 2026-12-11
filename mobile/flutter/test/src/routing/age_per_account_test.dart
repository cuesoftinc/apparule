import 'dart:async';

import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';

const AuthSession _ada = AuthSession(uid: 'uid-ada', email: 'ada@example.com');
const AuthSession _bola = AuthSession(
  uid: 'uid-bola',
  email: 'bola@example.com',
);

/// Signs in whichever account is next, so two accounts share one device.
class _Accounts implements AuthRepository {
  AuthSession next = _ada;
  AuthSession? current;
  final StreamController<AuthSession?> _changes =
      StreamController<AuthSession?>.broadcast();

  @override
  Future<AuthSession?> restoreSession() async => current;

  @override
  Future<AuthSession> signInWithGoogle() async {
    current = next;
    _changes.add(current);
    return next;
  }

  @override
  Future<AuthSession> signInWithApple() => signInWithGoogle();

  @override
  Future<EmailCodeSent> requestEmailCode(String email) async =>
      const EmailCodeSent(
        expiresIn: Duration(minutes: 10),
        resendAfter: Duration(seconds: 30),
      );

  @override
  Future<AuthSession> verifyEmailCode(String email, String code) =>
      signInWithGoogle();

  @override
  Future<EmailCodeSent> requestPhoneCode(String phone) =>
      requestEmailCode(phone);

  @override
  Future<AuthSession> verifyPhoneCode(String phone, String code) =>
      verifyEmailCode(phone, code);

  @override
  Future<void> signOut() async {
    current = null;
    _changes.add(null);
  }

  @override
  Stream<AuthSession?> sessionChanges() => _changes.stream;
}

/// Each account's answer, read over a slow network as the engine's is.
class _SlowAnswers extends AgeConsentRepositoryFake {
  _SlowAnswers(String? Function() account) : super(account: account);

  @override
  Future<bool> isDone() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return super.isDone();
  }
}

/// An answer that cannot be read (offline, or the engine failing).
class _Unreadable extends AgeConsentRepositoryFake {
  @override
  Future<bool> isDone() => Future<bool>.error(StateError('offline'));
}

void main() {
  Future<void> signIn(
    WidgetTester tester,
    _Accounts auth,
    AuthSession who,
  ) async {
    auth.next = who;
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
  }

  Future<void> signOut(WidgetTester tester, _Accounts auth) async {
    await auth.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
  }

  testWidgets('each account answers the age question once, whatever this '
      'device saw before', (tester) async {
    final auth = _Accounts();
    final consent = _SlowAnswers(() => auth.current?.uid);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: auth,
      ageConsentRepository: consent,
      preferences: <String, Object>{
        AgeConsentRepositoryFake.doneKeyFor(_ada.uid): true,
      },
    );

    // Ada answered on this device before: straight home.
    await signIn(tester, auth, _ada);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(AgeConsentScreen), findsNothing);

    // Bola signs in on the same device and has not answered: the sign-in
    // waits for Bola's own answer (never Ada's) and then asks.
    await signOut(tester, auth);
    auth.next = _bola;
    await tester.tap(find.text('Continue with Google'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byType(HomeScreen), findsNothing, reason: 'frame $i');
    }
    await tester.pumpAndSettle();
    expect(find.byType(AgeConsentScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    await tester.tap(find.text('I am 18 or older'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    // The body step follows the age step; Skip leaves it.
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    // Neither is asked again.
    for (final who in <AuthSession>[_ada, _bola]) {
      await signOut(tester, auth);
      await signIn(tester, auth, who);
      expect(find.byType(AgeConsentScreen), findsNothing, reason: who.uid);
      expect(find.byType(HomeScreen), findsOneWidget, reason: who.uid);
    }
  });

  testWidgets('an answer that cannot be read does not hold the account on '
      'the age question', (tester) async {
    final auth = _Accounts();
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: auth,
      ageConsentRepository: _Unreadable(),
      preferences: <String, Object>{},
    );

    await signIn(tester, auth, _ada);
    expect(find.byType(AgeConsentScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a restored session whose answer cannot be read goes in', (
    tester,
  ) async {
    final auth = _Accounts()..current = _ada;
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: auth,
      ageConsentRepository: _Unreadable(),
      preferences: <String, Object>{},
    );

    expect(find.byType(AgeConsentScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
