/// The auth error surface the UI handles (flows/auth.md §4) — SDK-specific
/// exceptions (`PlatformException`, `DioException`) never
/// cross the repository boundary.
enum AuthErrorCode {
  /// Sheet/popup dismissed (or interrupted) — silent return, screen
  /// unchanged (flows/auth.md §4).
  canceled,

  /// Connection failure or timeout: offline notice + retry.
  network,

  /// Disabled account: "This account has been disabled".
  userDisabled,

  /// The email belongs to an account linked to a different Apple ID.
  accountConflict,

  /// The emailed code is wrong, expired or already used.
  codeInvalid,

  /// Too many codes or attempts; wait and try again.
  rateLimited,

  /// The address is not a valid email address.
  invalidEmail,

  /// The API could not tell the request comes from this app: update the
  /// app and try again.
  proofRequired,

  /// The API could not run its check right now: try again in a few minutes.
  proofUnavailable,

  /// Anything else — generic retry copy; details carried for logging.
  unknown,
}

/// Repository-boundary auth failure carrying a UI-mappable [code].
class AuthException implements Exception {
  const AuthException(this.code, [this.message]);

  final AuthErrorCode code;

  /// Underlying SDK detail, for logs — never rendered verbatim.
  final String? message;

  @override
  String toString() =>
      'AuthException(${code.name}${message == null ? '' : ': $message'})';
}
