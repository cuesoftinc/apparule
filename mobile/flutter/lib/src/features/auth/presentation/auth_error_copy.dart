import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';

/// flows/auth.md §4 → copy for a failed sign-in step. A dismissed provider
/// sheet never reaches state, so `canceled` falls back with `unknown`.
String authErrorCopy(AppLocalizations l10n, Object? error) {
  final code = error is AuthException ? error.code : AuthErrorCode.unknown;
  return switch (code) {
    AuthErrorCode.network => l10n.signInErrorNetwork,
    AuthErrorCode.userDisabled => l10n.signInErrorDisabled,
    AuthErrorCode.accountConflict => l10n.signInErrorAccountConflict,
    AuthErrorCode.codeInvalid => l10n.emailCodeError,
    AuthErrorCode.rateLimited => l10n.signInErrorRateLimited,
    AuthErrorCode.invalidEmail => l10n.signInErrorEmailFormat,
    AuthErrorCode.proofRequired => l10n.signInErrorProofRequired,
    AuthErrorCode.proofUnavailable => l10n.signInErrorProofUnavailable,
    AuthErrorCode.canceled || AuthErrorCode.unknown => l10n.signInErrorGeneric,
  };
}
