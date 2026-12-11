import 'dart:async';

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// BarScrollController — turns scrolling into two amounts, each 0 to 1:
/// [hidden], how far the top bar has left (scrolling down hides it over
/// [AppScrollTokens.hideDistance] dp), and [shrunk], how far the tab bar has
/// tightened (over [AppScrollTokens.shrinkDistance] dp). Scrolling up brings
/// both back over the shorter [AppScrollTokens.revealDistance]; at the top of
/// the list both are 0; when the finger lifts each settles to 0 or 1. One
/// controller serves every bar that reacts to the same scroller.
class BarScrollController extends ChangeNotifier {
  BarScrollController({required TickerProvider vsync})
    : _settle = AnimationController(
        vsync: vsync,
        duration: AppDurationTokens.bar,
      ) {
    _settle.addListener(() {
      final t = _curve.transform(_settle.value);
      _hidden = _hiddenFrom + (_hiddenTo - _hiddenFrom) * t;
      _shrunk = _shrunkFrom + (_shrunkTo - _shrunkFrom) * t;
      notifyListeners();
    });
  }

  final AnimationController _settle;
  static const Curve _curve = Curves.easeOutCubic;
  double _hidden = 0;
  double _hiddenFrom = 0;
  double _hiddenTo = 0;
  double _shrunk = 0;
  double _shrunkFrom = 0;
  double _shrunkTo = 0;

  /// 0 when the top bar is fully shown, 1 when fully hidden.
  double get hidden => _hidden;

  /// Brings the top bar back at once.
  void show() => _set(0, _shrunk);

  /// 0 when the tab bar is at full size, 1 when fully tightened.
  double get shrunk => _shrunk;

  /// Feed this from a `NotificationListener<ScrollNotification>` around the
  /// scroller. Only the primary vertical scroller counts.
  bool handle(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (n.metrics.pixels <= 0) {
        _set(0, 0);
      } else if (delta > 0) {
        _set(
          _hidden + delta / AppScrollTokens.hideDistance,
          _shrunk + delta / AppScrollTokens.shrinkDistance,
        );
      } else if (delta < 0) {
        _set(
          _hidden + delta / AppScrollTokens.revealDistance,
          _shrunk + delta / AppScrollTokens.revealDistance,
        );
      }
    } else if (n is ScrollEndNotification) {
      _hiddenFrom = _hidden;
      _shrunkFrom = _shrunk;
      _hiddenTo = _hidden > 0.5 ? 1 : 0;
      _shrunkTo = _shrunk > 0.5 ? 1 : 0;
      if (_hiddenTo != _hidden || _shrunkTo != _shrunk) {
        unawaited(_settle.forward(from: 0));
      }
    }
    return false;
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
  void reset() => _set(0, 0);

  void _set(double hidden, double shrunk) {
    _settle.stop();
    final h = hidden.clamp(0.0, 1.0);
    final s = shrunk.clamp(0.0, 1.0);
    if (h == _hidden && s == _shrunk) return;
    _hidden = h;
    _shrunk = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _settle.dispose();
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
