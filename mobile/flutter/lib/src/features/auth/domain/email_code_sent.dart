/// What the API reports after it accepts an emailed-code request: it answers
/// the same for any address, so this never says whether an account exists.
class EmailCodeSent {
  const EmailCodeSent({required this.expiresIn, required this.resendAfter});

  /// How long the code stays valid.
  final Duration expiresIn;

  /// How long to wait before asking for another code.
  final Duration resendAfter;
}
