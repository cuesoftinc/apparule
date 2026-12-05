import 'dart:async';

import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sign_in_view_model.g.dart';

/// C1's ViewModel (1:1 with `SignInScreen`) — owns the sign-in action state:
/// idle → loading → idle/error. Navigation is not its job: the router's
/// auth redirect reacts to the session provider once the repository
/// lands a session.
@riverpod
class SignInViewModel extends _$SignInViewModel {
  @override
  FutureOr<void> build() {}

  /// "Continue with Google". A dismissed sheet resolves silently — screen
  /// unchanged (flows/auth.md §4); other failures surface as
  /// [AuthException] on the error state for the View to map to copy.
  Future<void> continueWithGoogle() => _run(
    () => ref.read(authRepositoryProvider).signInWithGoogle(),
  );

  /// "Continue with Apple" — same handling as Google.
  Future<void> continueWithApple() => _run(
    () => ref.read(authRepositoryProvider).signInWithApple(),
  );

  /// Asks for a code to be emailed. Returns what the API reported, or null
  /// when it failed (the error state carries why).
  Future<EmailCodeSent?> requestEmailCode(String email) async {
    if (state.isLoading) return null;
    state = const AsyncLoading<void>();
    try {
      final sent = await ref
          .read(authRepositoryProvider)
          .requestEmailCode(email);
      state = const AsyncData<void>(null);
      return sent;
    } on AuthException catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
      return null;
    }
  }

  /// Redeems the emailed code; the router redirect takes over on success.
  Future<void> verifyEmailCode(String email, String code) => _run(
    () => ref.read(authRepositoryProvider).verifyEmailCode(email, code),
  );

  Future<void> _run(Future<Object?> Function() signIn) async {
    if (state.isLoading) return;
    state = const AsyncLoading<void>();
    try {
      await signIn();
      state = const AsyncData<void>(null);
    } on AuthException catch (error, stackTrace) {
      if (error.code == AuthErrorCode.canceled) {
        state = const AsyncData<void>(null);
        return;
      }
      state = AsyncError<void>(error, stackTrace);
    }
  }
}
