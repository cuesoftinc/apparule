import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Only one video plays at a time: each video that wants to play claims a
/// priority (the Reels tab outranks a feed card, a feed card ranks by how
/// much of it shows) and only the highest claim plays; the rest hold their
/// poster. Later claims win ties.
class ReelPlaybackArbiter extends ChangeNotifier {
  final Map<Object, ({double priority, int order})> _claims =
      <Object, ({double priority, int order})>{};
  int _order = 0;
  Object? _winner;

  Object? get winner => _winner;

  bool isWinner(Object token) => _winner == token;

  void claim(Object token, double priority) {
    final old = _claims[token];
    if (old != null && old.priority == priority) return;
    _claims[token] = (priority: priority, order: old?.order ?? _order++);
    _elect();
  }

  void release(Object token) {
    if (_claims.remove(token) != null) _elect();
  }

  void _elect() {
    Object? best;
    ({double priority, int order})? bestClaim;
    for (final entry in _claims.entries) {
      final c = entry.value;
      if (bestClaim == null ||
          c.priority > bestClaim.priority ||
          (c.priority == bestClaim.priority && c.order > bestClaim.order)) {
        best = entry.key;
        bestClaim = c;
      }
    }
    if (best == _winner) return;
    _winner = best;
    notifyListeners();
  }
}

final Provider<ReelPlaybackArbiter> reelPlaybackArbiterProvider =
    Provider<ReelPlaybackArbiter>((ref) {
      final arbiter = ReelPlaybackArbiter();
      ref.onDispose(arbiter.dispose);
      return arbiter;
    });
