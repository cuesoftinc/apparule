import 'dart:async';

import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Reports one impression for [serveId] once the card has been at least 50%
/// visible for one second (D77); [reportAdClick] reports a click.
/// The engine counts a serve id once, so a card that scrolls away and back
/// reports at most once.
class AdImpressionTracker extends ConsumerStatefulWidget {
  const AdImpressionTracker({
    required this.serveId,
    required this.child,
    this.dwell = const Duration(seconds: 1),
    this.poll = const Duration(milliseconds: 250),
    super.key,
  });

  final String serveId;
  final Widget child;
  final Duration dwell;
  final Duration poll;

  @override
  ConsumerState<AdImpressionTracker> createState() =>
      _AdImpressionTrackerState();
}

class _AdImpressionTrackerState extends ConsumerState<AdImpressionTracker> {
  Timer? _timer;
  Duration _visible = Duration.zero;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.poll, (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// The share of the card on screen, against the card or the screen,
  /// whichever is smaller.
  double _fraction() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return 0;
    final screen = MediaQuery.sizeOf(context);
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final shown = bottom.clamp(0, screen.height) - top.clamp(0, screen.height);
    final basis = box.size.height < screen.height
        ? box.size.height
        : screen.height;
    return basis <= 0 ? 0 : shown / basis;
  }

  void _tick() {
    if (_sent || !mounted) return;
    if (_fraction() >= 0.5) {
      _visible += widget.poll;
      if (_visible >= widget.dwell) {
        _sent = true;
        _timer?.cancel();
        unawaited(
          ref
              .read(adsRepositoryProvider)
              .event(widget.serveId, click: false)
              .onError<Object>((_, _) {}),
        );
      }
    } else {
      _visible = Duration.zero;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reports a click (the call to action tapped) for [serveId]; the engine
/// counts one per serve id.
void reportAdClick(WidgetRef ref, String serveId) {
  unawaited(
    ref
        .read(adsRepositoryProvider)
        .event(serveId, click: true)
        .onError<Object>((_, _) {}),
  );
}
