import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:flutter/foundation.dart';

/// How one purchase ended once the store and the server had both answered.
enum IapEnd {
  /// The server credited the budget and the transaction was finished.
  settled,

  /// Waiting: the store needs an approval (Ask to Buy) or the server has not
  /// confirmed yet. Nothing was finished; the store hands it back next launch.
  pending,

  /// The buyer closed the payment sheet.
  cancelled,

  /// The store or the server refused it.
  failed,
}

/// One purchase's end, for whoever is waiting on that product.
@immutable
class IapOutcome {
  const IapOutcome({
    required this.productId,
    required this.end,
    this.reference = '',
  });

  final String productId;
  final IapEnd end;

  /// The checkout reference the server credited ([IapEnd.settled] only).
  final String reference;
}

/// Delivers every purchase the store reports: sends its signed transaction to
/// the server and finishes it only once the server has credited the budget.
/// One listener serves a purchase made now, one left unfinished by an earlier
/// run (a crash, no network) and a restored one, so none is lost or finished
/// early.
class IapDelivery {
  IapDelivery({
    required this.store,
    required this.repo,
    this.retryEvery = const Duration(seconds: 2),
    this.patience = const Duration(minutes: 2),
  });

  final IapStore store;
  final AdsRepository repo;
  final Duration retryEvery;

  /// How long one delivery keeps asking before it leaves the purchase
  /// unfinished for the next launch.
  final Duration patience;

  final StreamController<IapOutcome> _outcomes =
      StreamController<IapOutcome>.broadcast();
  final Set<String> _inFlight = <String>{};
  StreamSubscription<IapPurchase>? _sub;

  /// Every purchase's end, as it happens.
  Stream<IapOutcome> get outcomes => _outcomes.stream;

  /// Starts listening to the store; the store then also replays what is
  /// still unfinished. Safe to call again.
  void start() {
    _sub ??= store.purchases.listen(
      (p) => unawaited(_handle(p)),
      onError: (Object _) {},
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _outcomes.close();
  }

  void _emit(IapOutcome o) {
    if (!_outcomes.isClosed) _outcomes.add(o);
  }

  Future<void> _handle(IapPurchase p) async {
    switch (p.status) {
      case IapStatus.pending:
        _emit(IapOutcome(productId: p.productId, end: IapEnd.pending));
      case IapStatus.canceled:
        _emit(IapOutcome(productId: p.productId, end: IapEnd.cancelled));
      case IapStatus.failed:
        _emit(IapOutcome(productId: p.productId, end: IapEnd.failed));
      case IapStatus.purchased:
      case IapStatus.restored:
        await _deliver(p);
    }
  }

  Future<void> _deliver(IapPurchase p) async {
    final key = p.transactionId ?? p.signedTransaction;
    if (p.signedTransaction.isEmpty || !_inFlight.add(key)) return;
    final deadline = DateTime.now().add(patience);
    try {
      while (true) {
        try {
          final state = await repo.verifyAppleTransaction(p.signedTransaction);
          if (state.settled) {
            await store.finish(p);
            _emit(
              IapOutcome(
                productId: p.productId,
                end: IapEnd.settled,
                reference: state.reference,
              ),
            );
            return;
          }
        } on Object catch (error) {
          if (_final(error)) {
            // A purchase Apple took back has nothing to deliver; any other
            // refusal (another account's, not understood) stays unfinished.
            if (apiErrorCode(error) == 'iap_transaction_revoked') {
              await store.finish(p);
            }
            _emit(IapOutcome(productId: p.productId, end: IapEnd.failed));
            return;
          }
        }
        if (DateTime.now().isAfter(deadline)) {
          _emit(IapOutcome(productId: p.productId, end: IapEnd.pending));
          return;
        }
        await Future<void>.delayed(retryEvery);
      }
    } finally {
      _inFlight.remove(key);
    }
  }

  /// A refusal that asking again will not change: the server understood and
  /// said no (a 4xx other than "slow down").
  static bool _final(Object error) {
    if (error is ApiFailure) {
      return error.status >= 400 && error.status < 500 && error.status != 429;
    }
    return false;
  }
}
