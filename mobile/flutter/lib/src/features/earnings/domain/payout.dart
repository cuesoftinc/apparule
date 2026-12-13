import 'package:freezed_annotation/freezed_annotation.dart';

part 'payout.freezed.dart';

/// Paystack KYC state on the payout account (pages.md B8/C13; web
/// `payout_account.kyc_state`). `lapsed` drives the persistent warn
/// banner: posts stop accepting requests, payouts queue until
/// re-verification.
enum KycState { pending, verified, lapsed }

/// The attached payout account (C13 verified state / the C14 status
/// line) — web `DesignerProfile.payout_account` parity.
@freezed
abstract class PayoutAccount with _$PayoutAccount {
  const factory PayoutAccount({
    required String providerRef,
    required String bankCode,
    required String bankName,
    required String accountLast4,
    required String accountName,
    required KycState kycState,
  }) = _PayoutAccount;
}

/// The designer-monetization state the C13/C14 surfaces read: whether a
/// designer profile exists and what payout account backs it. The account
/// domain (profile feature) deliberately doesn't carry this —
/// repositories never reference each other (mobile-implementation.md §3).
/// [payoutsAvailable] is false for an account the API never pays (`GET /me`
/// `designer.payouts_available`), which is offered no payout setup.
@freezed
abstract class DesignerStatus with _$DesignerStatus {
  const factory DesignerStatus({
    @Default(false) bool enabled,
    String? username,
    String? displayName,
    String? bio,
    PayoutAccount? payoutAccount,
    @Default(true) bool payoutsAvailable,

    /// Set while three escrow-timeout strikes in 90 days hold the designer's
    /// posts from new requests (GET /me designer.paused_at).
    DateTime? pausedAt,
  }) = _DesignerStatus;
}

/// A resolved bank account — the Paystack name-resolution result the
/// C13 form confirms against the profile (web `BankResolution`).
@freezed
abstract class BankResolution with _$BankResolution {
  const factory BankResolution({
    required String accountName,
    required String bankCode,
    required String accountNumber,
  }) = _BankResolution;
}

/// One bank the C13 Select offers: the payment provider's code and name.
@freezed
abstract class BankOption with _$BankOption {
  const factory BankOption({required String code, required String name}) =
      _BankOption;
}

/// Where the designer can be paid out (`GET /designer/banks`): their own
/// profile country, whether a payout account can be added there today, and
/// the provider's banks when it can.
@immutable
class PayoutBanks {
  const PayoutBanks({
    required this.country,
    required this.available,
    required this.banks,
    this.route = PayoutRoute.paystack,
  });

  /// How a designer in [country] is paid: a Paystack bank account, a Stripe
  /// Connect account, or not at all yet.
  final PayoutRoute route;

  /// The profile's country (ISO 3166); null when the profile names none.
  final String? country;
  final bool available;
  final List<BankOption> banks;
}

/// How a designer is paid, by the profile's country (`route` of
/// `GET /designer/banks`).
enum PayoutRoute { paystack, stripe, none }

/// A Stripe Connect Express account as Stripe last reported it: not started,
/// pending (unfinished or under review), needing more information, or active.
enum ConnectState { none, pending, needsInfo, active }

/// The Stripe Connect payout status (`connect` of `GET /designer/payout-account`).
@immutable
class ConnectStatus {
  const ConnectStatus({required this.state, this.due = const <String>[]});

  final ConnectState state;

  /// What Stripe still asks for, as Stripe names it.
  final List<String> due;
}
