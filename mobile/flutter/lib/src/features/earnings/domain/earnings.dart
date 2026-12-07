import 'package:freezed_annotation/freezed_annotation.dart';

part 'earnings.freezed.dart';

/// C14 ledger row kinds (design.md §8.2b earnings rows; web
/// `EarningsEntry.kind`).
enum EarningsEntryKind { payout, escrowHeld, feeLine }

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

    /// The ISO 4217 code the server names; empty when it names none.
    @Default('') String currency,
    String? label,
    String? orderNumber,
    String? providerRef,
    @Default(false) bool held,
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

    /// The ISO 4217 code the server names; empty when it names none (a
    /// designer with no payments yet), and no currency is assumed.
    @Default('') String currency,
    @Default(<EarningsEntry>[]) List<EarningsEntry> transactions,
  }) = _Earnings;
}
