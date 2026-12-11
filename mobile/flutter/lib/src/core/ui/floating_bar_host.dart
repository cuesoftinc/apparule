import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// How far above the screen's bottom edge a resting floating bar sits: the
/// safe-area inset less the dip [AppLayoutTokens.barSafeOverlap] the bar
/// makes into it, never under [AppLayoutTokens.barBottom].
double floatingBarRestOffset(BuildContext context) => math.max(
  AppLayoutTokens.barBottom,
  MediaQuery.viewPaddingOf(context).bottom - AppLayoutTokens.barSafeOverlap,
);

/// FloatingBarHost — a body with a bar that floats over its bottom edge. The
/// body runs the full height under the bar (content shows through and around
/// it) and its `MediaQuery` bottom padding grows by the bar's height, so a
/// scroller that pads with `appScrollPadding` or a `SafeArea` stops its last
/// item clear of the bar. With the keyboard up the bar rides on top of it.
///
/// The host owns no Scaffold: place it in a Scaffold with
/// `resizeToAvoidBottomInset: false`.
class FloatingBarHost extends StatefulWidget {
  const FloatingBarHost({required this.body, required this.bar, super.key});

  final Widget body;

  /// The floating bar (a `FloatingGlass` composition). Its width is the
  /// host's width less [AppLayoutTokens.barMargin] each side unless it sizes
  /// itself narrower, in which case it is centred.
  final Widget bar;

  @override
  State<FloatingBarHost> createState() => _FloatingBarHostState();
}

class _FloatingBarHostState extends State<FloatingBarHost> {
  final GlobalKey _barKey = GlobalKey();
  double _barHeight = 0;

  void _measure() {
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    final height = box != null && box.hasSize ? box.size.height : 0.0;
    if (height != _barHeight && mounted) setState(() => _barHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final offset = keyboard > 0
        ? keyboard + AppLayoutTokens.barBottom
        : floatingBarRestOffset(context);
    final inset = offset + _barHeight + AppSpaceTokens.s8;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(bottom: inset),
            ),
            child: widget.body,
          ),
        ),
        Positioned(
          left: AppLayoutTokens.barMargin,
          right: AppLayoutTokens.barMargin,
          bottom: offset,
          child: Center(
            heightFactor: 1,
            child: KeyedSubtree(key: _barKey, child: widget.bar),
          ),
        ),
      ],
    );
  }
}
