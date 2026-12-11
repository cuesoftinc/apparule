import 'dart:async';

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// BarScrollController — turns scrolling into a bar's hidden amount, 0
/// (shown) to 1 (hidden). Scrolling down hides it over
/// [AppScrollTokens.hideDistance] dp; scrolling up brings it back over the
/// shorter [AppScrollTokens.revealDistance]; at the top of the list it is
/// always shown; when the finger lifts it settles to shown or hidden. One
/// controller serves every bar that reacts to the same scroller.
class BarScrollController extends ChangeNotifier {
  BarScrollController({required TickerProvider vsync})
    : _settle = AnimationController(
        vsync: vsync,
        duration: AppDurationTokens.bar,
      ) {
    _settle.addListener(() {
      _hidden =
          _settleFrom +
          (_settleTo - _settleFrom) * _curve.transform(_settle.value);
      notifyListeners();
    });
  }

  final AnimationController _settle;
  static const Curve _curve = Curves.easeOutCubic;
  double _hidden = 0;
  double _settleFrom = 0;
  double _settleTo = 0;

  /// 0 when the bar is fully shown, 1 when fully hidden.
  double get hidden => _hidden;

  /// Brings the bar back at once.
  void show() => _set(0);

  /// Feed this from a `NotificationListener<ScrollNotification>` around the
  /// scroller. Only the primary vertical scroller counts.
  bool handle(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (n.metrics.pixels <= 0) {
        _set(0);
      } else if (delta > 0) {
        _set(_hidden + delta / AppScrollTokens.hideDistance);
      } else if (delta < 0) {
        _set(_hidden + delta / AppScrollTokens.revealDistance);
      }
    } else if (n is ScrollEndNotification) {
      _settleTo = _hidden > 0.5 ? 1 : 0;
      if (_settleTo != _hidden) {
        _settleFrom = _hidden;
        unawaited(_settle.forward(from: 0));
      }
    }
    return false;
  }

  void _set(double value) {
    _settle.stop();
    final clamped = value.clamp(0.0, 1.0);
    if (clamped == _hidden) return;
    _hidden = clamped;
    notifyListeners();
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }
}

/// BarScrollListener — wraps a scroller so [controller] follows it.
class BarScrollListener extends StatelessWidget {
  const BarScrollListener({
    required this.controller,
    required this.child,
    super.key,
  });

  final BarScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: controller.handle,
        child: child,
      );
}

/// HideOnScrollBar — slides [child] off its edge by [extent] dp as
/// [controller] hides it, and fades it out. [fromTop] is the top bar;
/// otherwise the bottom bar slides down. A hidden bar takes no taps.
class HideOnScrollBar extends StatelessWidget {
  const HideOnScrollBar({
    required this.controller,
    required this.child,
    this.extent = AppScrollTokens.hideDistance,
    this.fromTop = true,
    super.key,
  });

  final BarScrollController controller;
  final Widget child;
  final double extent;
  final bool fromTop;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final t = controller.hidden;
      return IgnorePointer(
        ignoring: t >= 1,
        child: Opacity(
          opacity: 1 - t,
          child: Transform.translate(
            offset: Offset(0, (fromTop ? -extent : extent) * t),
            child: child,
          ),
        ),
      );
    },
    child: child,
  );
}
