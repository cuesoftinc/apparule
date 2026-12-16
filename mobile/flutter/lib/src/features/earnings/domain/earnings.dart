import 'package:freezed_annotation/freezed_annotation.dart';

part 'earnings.freezed.dart';

/// C14 ledger row kinds (design.md §8.2b earnings rows; web
/// `EarningsEntry.kind`).
enum EarningsEntryKind { payout, escrowHeld, escrowFrozen, feeLine, refund }

/// One C14 ledger line — payouts read negative (money leaving the
/// released balance for the bank), escrow holds carry the order's gross
/// amount while `held` (the ratified C14 canvas semantics, 267:8613).
@freezed
abstract class EarningsEntry with _$EarningsEntry {
  const factory EarningsEntry({
    required String id,
    required EarningsEntryKind kind,
    required int amountCents,
    required DateTime createdAt,
    required String currency,
    String? label,
    String? orderNumber,
    String? providerRef,
    @Default(false) bool held,

    /// On a payout Paystack accepted: it is paid out and lands the next
    /// working day. A payout held for an OTP is `held`, not `sent`.
    @Default(false) bool sent,

    /// On a payout whose transfer died at the provider: no money left.
    @Default(false) bool failed,

    /// On a held payment of a shipped order: when it releases if the
    /// shopper does nothing.
    DateTime? releaseAt,
  }) = _EarningsEntry;
}

/// The C14 summary + ledger (web `Earnings` parity): available is the
/// released balance, pending the escrow still held on open orders — it
/// releases when delivery is confirmed.
@freezed
abstract class Earnings with _$Earnings {
  const factory Earnings({
    required int availableCents,
    required int pendingCents,
    required String currency,

    /// Held on orders under dispute until support decides.
    @Default(0) int frozenCents,
    @Default(<EarningsEntry>[]) List<EarningsEntry> transactions,
  }) = _Earnings;
}
