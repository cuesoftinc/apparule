import 'dart:async';

import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'email_sign_in_view_model.g.dart';

/// The email request and code screens' ViewModel — owns the emailed-code
/// action state: idle → loading → idle/error. The request step leaves the
/// address and the API's answer in [EmailSignInDraft] for the code step;
/// the router's auth redirect takes over once a code is redeemed.
@riverpod
class EmailSignInViewModel extends _$EmailSignInViewModel {
  @override
  FutureOr<void> build() {}

  /// Asks for a code to be emailed to [email]. The API answers the same for
  /// any address, so success never says whether an account exists. Returns
  /// whether a code was sent; the error state carries why not.
  Future<bool> requestCode(String email, {bool phone = false}) async {
    if (state.isLoading) return false;
    state = const AsyncLoading<void>();
    try {
      final repository = ref.read(authRepositoryProvider);
      final sent = phone
          ? await repository.requestPhoneCode(email)
          : await repository.requestEmailCode(email);
      ref
          .read(emailSignInDraftProvider.notifier)
          .sent(email, sent, phone: phone);
      state = const AsyncData<void>(null);
      return true;
    } on AuthException catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
      return false;
    }
  }

  /// Redeems the emailed [code] for the draft's address.
  Future<void> verifyCode(String code) async {
    final draft = ref.read(emailSignInDraftProvider);
    if (draft == null || state.isLoading) return;
    state = const AsyncLoading<void>();
    try {
      final repository = ref.read(authRepositoryProvider);
      if (draft.phone) {
        await repository.verifyPhoneCode(draft.address, code);
      } else {
        await repository.verifyEmailCode(draft.address, code);
      }
      ref.read(emailSignInDraftProvider.notifier).clear();
      state = const AsyncData<void>(null);
    } on AuthException catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
    }
  }

  /// Drops a shown error once the person edits the field again.
  void clearError() {
    if (state.hasError) state = const AsyncData<void>(null);
  }
}
