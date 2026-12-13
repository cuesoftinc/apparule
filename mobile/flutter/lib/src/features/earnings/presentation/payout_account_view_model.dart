import 'dart:async';

import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'payout_account_view_model.freezed.dart';
part 'payout_account_view_model.g.dart';

/// The C13 payout-form phase — the four canvas frames: the idle form,
/// "Checking with your bank…", the resolved name confirm, and the failed
/// state with retry (+ support link, pages.md B8's after-3-fails rule) —
/// and `unavailable`, the API's final word that this account never takes
/// payout details: no retry, and the inputs stop taking edits.
enum PayoutFormPhase { idle, resolving, resolved, failed, unavailable }

/// C13 banking-form state (Paystack resolution states, pages.md B8).
@freezed
abstract class PayoutFormState with _$PayoutFormState {
  const factory PayoutFormState({
    @Default(<BankOption>[]) List<BankOption> banks,
    BankOption? bank,
    @Default('') String accountNumber,
    @Default(PayoutFormPhase.idle) PayoutFormPhase phase,
    BankResolution? resolution,
    @Default(0) int failCount,
    @Default(false) bool saving,
  }) = _PayoutFormState;
}

/// Where the designer is paid out (`GET /designer/banks`): their profile's
/// country and its banks; a failed read can be asked again by invalidating
/// it.
final FutureProvider<PayoutBanks> payoutBanksProvider =
    FutureProvider.autoDispose<PayoutBanks>(
      (ref) => ref.watch(earningsRepositoryProvider).banks(),
    );

/// The Stripe Connect payout status for a designer paid through Stripe
/// (`GET /designer/payout-account`); invalidate it to read it again.
final FutureProvider<ConnectStatus> connectStatusProvider =
    FutureProvider.autoDispose<ConnectStatus>(
      (ref) => ref.watch(earningsRepositoryProvider).connectStatus(),
    );

/// C13 payout form — resolve on a complete (bank, 10-digit) pair;
/// save attaches the resolved account and re-derives the status
/// surfaces (C8 banner, C14 chip, settings row).
///
/// In-flight semantics (CLASS 8, D03): edits SUPERSEDE — every input
/// change while a resolve is in flight starts a fresh resolve owning a
/// new token, and a completed resolve whose token is stale is simply
/// dropped (the newer one owns the state). `resolving` therefore always
/// terminates in resolved/failed/unavailable/idle, whatever the call
/// throws; the phase can never wedge with the spinner up and no Save or
/// Retry in reach.
@riverpod
class PayoutAccountViewModel extends _$PayoutAccountViewModel {
  /// The supersede token — bumped by every resolve start AND every
  /// incomplete-input reset, so an in-flight result can always tell it
  /// has been overtaken.
  int _resolveToken = 0;

  @override
  PayoutFormState build() {
    // The bank list follows payoutBanksProvider: its first answer, an
    // answer after a retry, and a new country's answer (Edit Profile) each
    // start the form again on the banks served. Watched, never copied in
    // from a listener: a new answer can land while a screen builds (a
    // paused route resuming), where setting state is not allowed.
    final known = ref.watch(payoutBanksProvider).value;
    final banks = known == null ? const <BankOption>[] : _offered(known);
    final before = stateOrNull;
    if (before == null) {
      unawaited(_checkPayouts());
      return PayoutFormState(banks: banks);
    }
    // The API's final word outlasts a new bank list.
    if (before.phase == PayoutFormPhase.unavailable) {
      return before.copyWith(banks: banks);
    }
    // A new list keeps the typed number, and the pick while it is still
    // offered; a pick no longer offered starts the check again.
    if (before.bank != null && banks.contains(before.bank)) {
      return before.copyWith(banks: banks);
    }
    _resolveToken++;
    return PayoutFormState(banks: banks, accountNumber: before.accountNumber);
  }

  /// An account `GET /me` says the API never pays opens on the final
  /// unavailable state, before any input.
  Future<void> _checkPayouts() async {
    try {
      final status = await ref.read(designerStatusProvider.future);
      if (!status.payoutsAvailable) {
        state = state.copyWith(phase: PayoutFormPhase.unavailable);
      }
    } on Object {
      // The form stays as it is; a refused submit still lands unavailable.
    }
  }

  static List<BankOption> _offered(PayoutBanks banks) =>
      banks.available ? banks.banks : const <BankOption>[];

  void setBank(BankOption bank) {
    if (state.phase == PayoutFormPhase.unavailable) return;
    state = state.copyWith(bank: bank);
    unawaited(_maybeResolve());
  }

  void setAccountNumber(String value) {
    if (state.phase == PayoutFormPhase.unavailable) return;
    state = state.copyWith(accountNumber: value);
    unawaited(_maybeResolve());
  }

  /// The failed state's "Retry verification".
  Future<void> retry() => _maybeResolve();

  /// The phase a failed call leaves: unavailable when the API says this
  /// account never takes payout details, else failed with one more fail.
  PayoutFormState _afterFailure(Object error) {
    if (error is EarningsException &&
        error.code == EarningsErrorCode.payoutsUnavailable) {
      return state.copyWith(phase: PayoutFormPhase.unavailable);
    }
    return state.copyWith(
      phase: PayoutFormPhase.failed,
      failCount: state.failCount + 1,
    );
  }

  Future<void> _maybeResolve() async {
    if (state.phase == PayoutFormPhase.unavailable) return;
    final bank = state.bank;
    if (bank == null || state.accountNumber.length != 10) {
      // Incomplete pair: invalidate any in-flight resolve and rest idle.
      _resolveToken++;
      if (state.phase != PayoutFormPhase.idle) {
        state = state.copyWith(phase: PayoutFormPhase.idle, resolution: null);
      }
      return;
    }
    final token = ++_resolveToken;
    state = state.copyWith(phase: PayoutFormPhase.resolving, resolution: null);
    try {
      final resolution = await ref
          .read(earningsRepositoryProvider)
          .resolveBank(bank.code, state.accountNumber);
      // Superseded mid-flight — the newer resolve owns the state.
      if (token != _resolveToken) return;
      state = state.copyWith(
        phase: PayoutFormPhase.resolved,
        resolution: resolution,
      );
    } on Object catch (error) {
      if (token != _resolveToken) return;
      state = _afterFailure(error);
    }
  }

  /// Attaches the resolved account; true on success.
  Future<bool> save() async {
    final bank = state.bank;
    if (bank == null || state.phase != PayoutFormPhase.resolved) return false;
    state = state.copyWith(saving: true);
    try {
      await ref
          .read(earningsRepositoryProvider)
          .attachPayoutAccount(bank.code, state.accountNumber);
      ref
        ..invalidate(designerStatusProvider)
        ..invalidate(earningsViewModelProvider);
      return true;
    } on Object catch (error) {
      state = _afterFailure(error);
      return false;
    } finally {
      state = state.copyWith(saving: false);
    }
  }
}
