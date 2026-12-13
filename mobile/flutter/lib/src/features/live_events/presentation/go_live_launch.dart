import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What Go Live setup hands the broadcast screen: the stream it opened and
/// the address its encoder publishes to. The address is shown once by the
/// API, so it travels in memory and is dropped when read.
class BroadcastLaunch {
  String? streamId;
  LiveIngest? ingest;

  /// The address left for [id], read once.
  LiveIngest? take(String id) {
    if (streamId != id) return null;
    final value = ingest;
    ingest = null;
    return value;
  }
}

final broadcastLaunchProvider = Provider<BroadcastLaunch>(
  (ref) => BroadcastLaunch(),
);
