import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'email_sign_in_draft.g.dart';

/// The address a code was just sent to and what the API said about it. The
/// code screen reads it; null means no request is in flight.
class EmailCodeDraft {
  const EmailCodeDraft({
    required this.address,
    required this.sent,
    this.phone = false,
  });

  final String address;

  /// The code was texted to a number, not emailed.
  final bool phone;
  final EmailCodeSent sent;
}

/// Carries the request step's result to the code step (kept in memory only,
/// cleared once the code is redeemed).
@Riverpod(keepAlive: true)
class EmailSignInDraft extends _$EmailSignInDraft {
  @override
  EmailCodeDraft? build() => null;

  void sent(String address, EmailCodeSent sent, {bool phone = false}) =>
      state = EmailCodeDraft(address: address, sent: sent, phone: phone);

  void clear() => state = null;
}
