import 'dart:async';

import 'package:apparule/src/core/data/session_ended.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_repository.g.dart';

/// Abstract auth repository (mobile-implementation.md §6/§9) —
/// `AuthRepositoryApi` is the real Google, Apple and emailed-code flows
/// over the API,
/// `AuthRepositoryFake` serves dev and tests over the same interface.
///
/// Failures cross this boundary only as `AuthException` — SDK exception
/// types never leak above the repository.
abstract class AuthRepository {
  /// Silent session restore on app start (§9) — never shows UI. Returns
  /// the restored session, or null when signed out.
  Future<AuthSession?> restoreSession();

  /// The interactive "Continue with Google" flow (flows/auth.md §3).
  ///
  /// Throws `AuthException` on failure — including
  /// `AuthErrorCode.canceled` when the sheet is dismissed, which callers
  /// treat as a silent return (flows/auth.md §4).
  Future<AuthSession> signInWithGoogle();

  /// The interactive "Continue with Apple" flow: the system sheet on iPhone
  /// and iPad, the same browser handoff as Google elsewhere. Throws
  /// `AuthException` like [signInWithGoogle].
  Future<AuthSession> signInWithApple();

  /// Emails a six-digit code to [email]; the API answers the same for any
  /// address. Throws `AuthException` (`rateLimited`, `invalidEmail`, ...).
  Future<EmailCodeSent> requestEmailCode(String email);

  /// Redeems the emailed [code] for a session. Throws `AuthException`
  /// (`codeInvalid`, `userDisabled`, `rateLimited`, ...).
  Future<AuthSession> verifyEmailCode(String email, String code);

  /// Texts a six-digit code to [phone] (E.164); the API answers the same
  /// for any number. Throws `AuthException` like [requestEmailCode].
  Future<EmailCodeSent> requestPhoneCode(String phone);

  /// Redeems the texted [code] for a session.
  Future<AuthSession> verifyPhoneCode(String phone, String code);

  /// SDK sign-out + purge of locally persisted tokens (flows/auth.md §2).
  Future<void> signOut();

  /// Session transitions after the initial restore (sign-in/sign-out).
  Stream<AuthSession?> sessionChanges();
}

/// Overridden per entrypoint (di.dart) — no default implementation exists;
/// dev runs the fake, prod swaps in the API implementation once `API_URL`
/// is set (mobile-implementation.md §6/§9).
@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) => throw UnimplementedError(
  'authRepository must be overridden with a *Fake or API '
  'implementation (mobile-implementation.md §6)',
);

/// App-wide session state (§5/§9): the first value is the silent restore
/// (the account kept with the stored token, or the token read back through
/// `/api/v1/me` when none is kept), then the stream
/// follows the repository's session transitions. The router redirect and
/// its `refreshListenable` hang off this provider.
///
/// Changes are subscribed BEFORE the restore resolves: repository change
/// streams don't replay, so a sign-in racing the silent restore must not
/// be lost — the restore result only lands if no transition beat it.
@Riverpod(keepAlive: true)
Stream<AuthSession?> authSession(Ref ref) {
  final repository = ref.watch(authRepositoryProvider);
  final controller = StreamController<AuthSession?>();
  var sawChange = false;
  final subscription = repository.sessionChanges().listen((session) {
    sawChange = true;
    controller.add(session);
  }, onError: controller.addError);
  Future<void> restore() async {
    try {
      final session = await repository.restoreSession();
      if (!sawChange && !controller.isClosed) controller.add(session);
    } on Object catch (error, stackTrace) {
      if (!controller.isClosed) controller.addError(error, stackTrace);
    }
  }

  // The API ended the session (401): the token is already cleared, so the
  // app reads as signed out and the router returns to sign-in.
  ref.listen(sessionEndedProvider, (previous, next) {
    sawChange = true;
    if (!controller.isClosed) controller.add(null);
  });
  unawaited(restore());
  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
}
