import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// BarScrollController — turns scrolling into two amounts, each 0 to 1:
/// [hidden], how far the top bar has left (scroll-linked: scrolling down
/// hides it over [AppScrollTokens.hideDistance] dp, scrolling up brings it
/// back over the shorter [AppScrollTokens.revealDistance]; when the finger
/// lifts it settles to shown or hidden), and [shrunk], the iOS tab bar's
/// state as iPhone Instagram draws it: it starts to tighten with the first
/// dp the list moves down, tied to the scroll delta, and snaps tight over
/// [AppDurationTokens.snap] once the list has moved
/// [AppScrollTokens.shrinkTrigger] dp, overshooting by about 4% as it
/// settles; [AppScrollTokens.shrinkReturn] dp of scroll up brings it back
/// the same way. A finger, a flick, the momentum after a lift and a Reels
/// page swipe all count; the bounce past either end of the list does not.
/// At the top of the list both amounts are 0. One controller serves every
/// bar that reacts to the same scroller.
class BarScrollController extends ChangeNotifier {
  BarScrollController({required TickerProvider vsync})
    : _settle = AnimationController(
        vsync: vsync,
        duration: AppDurationTokens.bar,
      ),
      _snap = AnimationController(
        vsync: vsync,
        duration: AppDurationTokens.snap,
      ) {
    _settle.addListener(() {
      _hidden =
          _hiddenFrom +
          (_hiddenTo - _hiddenFrom) * _curve.transform(_settle.value);
      notifyListeners();
    });
    _ease = AnimationController(vsync: vsync, duration: AppDurationTokens.base)
      ..addListener(() {
        _drift = _relaxFrom * (1 - Curves.easeOut.transform(_ease.value));
        notifyListeners();
      });
    _snap.addListener(() {
      _base =
          _shrunkFrom +
          (_shrunkTo - _shrunkFrom) *
              AppEasingTokens.snap.transform(_snap.value);
      notifyListeners();
    });
  }

  final AnimationController _settle;
  final AnimationController _snap;
  static const Curve _curve = Curves.easeOutCubic;
  double _hidden = 0;
  double _hiddenFrom = 0;
  double _hiddenTo = 0;
  double _base = 0;
  double _drift = 0;
  double _shrunkFrom = 0;
  double _shrunkTo = 0;
  double _down = 0;
  double _up = 0;
  ScrollNotification? _last;
  Timer? _idle;
  double _relaxFrom = 0;
  late final AnimationController _ease;
  bool _disposed = false;

  /// Set from the platform's reduce-motion setting: the tab bar then jumps
  /// between its two sizes with no nudge and no animation.
  bool reduceMotion = false;

  /// 0 when the top bar is fully shown, 1 when fully hidden.
  double get hidden => _hidden;

  /// Brings the top bar back at once.
  void show() => _setHidden(0);

  /// 0 when the tab bar is at full size, 1 when tightened.
  double get shrunk => (_base + _drift).clamp(-0.1, 1.1);

  /// Feed this from a `NotificationListener<ScrollNotification>` around the
  /// scroller. Only the primary vertical scroller counts, and a notification
  /// seen twice (a scroller inside another listener) counts once.
  bool handle(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (identical(n, _last)) return false;
    _last = n;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      final metrics = n.metrics;
      if (metrics.pixels <= metrics.minScrollExtent) {
        _setHidden(0);
        _down = 0;
        _up = 0;
        _drift = 0;
        _snapTo(0);
      } else if (_bouncing(metrics, delta)) {
        // The bounce past either end, out and back, moves nothing.
      } else if (delta > 0) {
        _up = math.max(0, _up - delta);
        _setHidden(_hidden + delta / AppScrollTokens.hideDistance);
        _scrolledDown(delta);
      } else if (delta < 0) {
        _down = math.max(0, _down + delta);
        _setHidden(_hidden + delta / AppScrollTokens.revealDistance);
        _scrolledUp(-delta);
      }
    } else if (n is ScrollStartNotification) {
      _idle?.cancel();
    } else if (n is ScrollEndNotification) {
      // A list that grows under a fling ends its scroll during layout; the
      // settle then starts once the frame is drawn.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!_disposed) _settleTop();
        });
      } else {
        _settleTop();
      }
      // The distance so far counts again if the finger comes back soon, so
      // short strokes add up; after a pause the bar eases back to its rest.
      _idle?.cancel();
      _idle = Timer(AppDurationTokens.shrinkMemory, _relax);
    }
    return false;
  }

  void _settleTop() {
    _hiddenFrom = _hidden;
    _hiddenTo = _hidden > 0.5 ? 1 : 0;
    if (_hiddenTo != _hidden) unawaited(_settle.forward(from: 0));
  }

  static bool _bouncing(ScrollMetrics metrics, double delta) {
    final before = metrics.pixels - delta;
    return metrics.outOfRange ||
        before > metrics.maxScrollExtent ||
        before < metrics.minScrollExtent;
  }

  void _relax() {
    _down = 0;
    _up = 0;
    if (_drift == 0) return;
    _relaxFrom = _drift;
    unawaited(_ease.forward(from: 0));
  }

  void _scrolledDown(double delta) {
    if (_shrunkTo == 1) return;
    _down += delta;
    if (_down >= AppScrollTokens.shrinkTrigger) {
      _snapTo(1);
      return;
    }
    _nudge(_down / AppScrollTokens.shrinkTrigger);
  }

  void _scrolledUp(double delta) {
    if (_shrunkTo == 0) return;
    _up += delta;
    if (_up >= AppScrollTokens.shrinkReturn) {
      _snapTo(0);
      return;
    }
    _nudge(-_up / AppScrollTokens.shrinkReturn);
  }

  /// The scroll-linked start of the move: [progress] (signed, -1 to 1) of
  /// the trigger distance moves the bar [AppScrollTokens.shrinkPreroll] of the
  /// way.
  void _nudge(double progress) {
    if (reduceMotion) return;
    _ease.stop();
    _drift = progress * AppScrollTokens.shrinkPreroll;
    notifyListeners();
  }

  /// A scroller that stops being scrollable (a short list, a new list) shows
  /// the bars.
  bool handleMetrics(ScrollMetricsNotification n) {
    if (n.depth == 0 &&
        n.metrics.axis == Axis.vertical &&
        n.metrics.maxScrollExtent <= 0) {
      reset();
    }
    return false;
  }

  /// Shows both bars at once (a new tab, a new screen).
  void reset() {
    _idle?.cancel();
    _ease.stop();
    _down = 0;
    _up = 0;
    _setHidden(0);
    _snap.stop();
    _drift = 0;
    _shrunkFrom = 0;
    _shrunkTo = 0;
    if (_base != 0) {
      _base = 0;
      notifyListeners();
    }
  }

  void _setHidden(double hidden) {
    _settle.stop();
    final h = hidden.clamp(0.0, 1.0);
    if (h == _hidden) return;
    _hidden = h;
    notifyListeners();
  }

  void _snapTo(double target) {
    if (target == _shrunkTo) return;
    _ease.stop();
    _down = 0;
    _up = 0;
    _shrunkFrom = shrunk;
    _shrunkTo = target;
    _drift = 0;
    _base = _shrunkFrom;
    if (reduceMotion) {
      _snap.stop();
      _base = target;
      notifyListeners();
      return;
    }
    unawaited(_snap.forward(from: 0));
  }

  @override
  void dispose() {
    _disposed = true;
    _idle?.cancel();
    _ease.dispose();
    _settle.dispose();
    _snap.dispose();
    super.dispose();
  }
}

/// BarScrollScope — the controller the shell makes, handed down to the tab
/// screens' scrollers ([BarScrollListener]), their top bars ([TopBarHost])
/// and the tab bar. Without a scope every bar stays shown.
class BarScrollScope extends InheritedWidget {
  const BarScrollScope({
    required this.controller,
    required super.child,
    super.key,
  });

  final BarScrollController controller;

  static BarScrollController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BarScrollScope>()?.controller;

  @override
  bool updateShouldNotify(BarScrollScope oldWidget) =>
      controller != oldWidget.controller;
}

/// BarScrollListener — wraps a scroller so [controller] (the nearest
/// [BarScrollScope]'s when null) follows it.
class BarScrollListener extends StatelessWidget {
  const BarScrollListener({required this.child, this.controller, super.key});

  final BarScrollController? controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bars = controller ?? BarScrollScope.maybeOf(context);
    if (bars == null) return child;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: bars.handleMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: bars.handle,
        child: child,
      ),
    );
  }
}

/// HideOnScrollBar — slides [child] off its edge by [extent] dp as
/// [controller] hides it, and fades it out. [fromTop] is the top bar;
/// otherwise the bottom bar slides down. A hidden bar takes no taps. With no
/// controller the bar stays shown.
class HideOnScrollBar extends StatelessWidget {
  const HideOnScrollBar({
    required this.controller,
    required this.child,
    this.extent = AppScrollTokens.hideDistance,
    this.fromTop = true,
    super.key,
  });

  final BarScrollController? controller;
  final Widget child;
  final double extent;
  final bool fromTop;

  @override
  Widget build(BuildContext context) {
    final bars = controller;
    if (bars == null) return child;
    return ListenableBuilder(
      listenable: bars,
      builder: (context, child) {
        final t = bars.hidden;
        return ExcludeSemantics(
          excluding: t >= 1,
          child: IgnorePointer(
            ignoring: t >= 1,
            child: Opacity(
              opacity: 1 - t,
              child: Transform.translate(
                offset: Offset(0, (fromTop ? -extent : extent) * t),
                child: child,
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// TopBarHost — a tab screen's top bar over its body. The body runs the full
/// height under the bar (its `MediaQuery` top padding grows by the bar's
/// height, so a `ListView` insets its first item below it) and the bar hides
/// on scroll down and floats back on scroll up, always shown at the top of
/// the list ([BarScrollScope]). The bar sits on [ground], so content passing
/// under it never shows through its controls. With [hides] false the bar
/// stays in flow above the body.
class TopBarHost extends StatefulWidget {
  const TopBarHost({
    required this.bar,
    required this.body,
    required this.ground,
    this.hides = true,
    super.key,
  });

  final Widget bar;
  final Widget body;
  final Color ground;
  final bool hides;

  @override
  State<TopBarHost> createState() => _TopBarHostState();
}

class _TopBarHostState extends State<TopBarHost> {
  final GlobalKey _barKey = GlobalKey();
  double _barHeight = 0;

  void _measure() {
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    final height = box != null && box.hasSize ? box.size.height : 0.0;
    if (height != _barHeight && mounted) setState(() => _barHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final bar = KeyedSubtree(
      key: _barKey,
      child: ColoredBox(color: widget.ground, child: widget.bar),
    );
    if (!widget.hides) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          bar,
          Expanded(child: BarScrollListener(child: widget.body)),
        ],
      );
    }
    final media = MediaQuery.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(
                top: media.padding.top + _barHeight,
              ),
            ),
            child: BarScrollListener(child: widget.body),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: HideOnScrollBar(
            controller: BarScrollScope.maybeOf(context),
            extent: _barHeight,
            child: bar,
          ),
        ),
      ],
    );
  }
}

/// BelowTopBar — [child] pushed down past a [TopBarHost]'s bar, for the body
/// states that do not scroll under it (loading, error, empty) so they sit in
/// the room below the bar. With no bar above it adds nothing.
class BelowTopBar extends StatelessWidget {
  const BelowTopBar({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
    child: child,
  );
}
