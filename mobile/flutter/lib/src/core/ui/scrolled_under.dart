import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ScrolledUnderSurface — the surface a header gets once the page's content
/// scrolls under it, as the iOS navigation bar and the Material top app bar
/// draw it: frosted glass over the page ground on iOS (the content passes
/// under it blurred), the solid page ground on Android, and a hairline along
/// its foot on both. At the top of the page it draws nothing, so the header
/// sits on the page as before.
///
/// It follows the nearest [ScrollNotificationObserver] (every [Scaffold]
/// holds one): the page's vertical scroller, never a row of chips or a
/// carousel. `AppHeader` wraps itself in one, so every header on every page
/// gets it.
class ScrolledUnderSurface extends StatefulWidget {
  const ScrolledUnderSurface({
    required this.child,
    this.enabled = true,
    this.platform,
    super.key,
  });

  final Widget child;

  /// False for a header over media, which has no surface of its own.
  final bool enabled;
  final AppPlatform? platform;

  @override
  State<ScrolledUnderSurface> createState() => ScrolledUnderSurfaceState();
}

/// The state of a [ScrolledUnderSurface]; [scrolledUnder] is read by tests.
class ScrolledUnderSurfaceState extends State<ScrolledUnderSurface> {
  ScrollNotificationObserverState? _observer;
  bool _scrolledUnder = false;

  /// Whether the page's content is scrolled under the header.
  bool get scrolledUnder => _scrolledUnder;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = widget.enabled
        ? ScrollNotificationObserver.maybeOf(context)
        : null;
    if (observer == _observer) return;
    _observer?.removeListener(_onScroll);
    _observer = observer?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification n) {
    // The page's own scroller, or a list inside a pager on it.
    if (n is! ScrollUpdateNotification || n.depth > 1) return;
    final metrics = n.metrics;
    final under = switch (metrics.axisDirection) {
      AxisDirection.down => metrics.extentBefore > 0,
      AxisDirection.up => metrics.extentAfter > 0,
      AxisDirection.left || AxisDirection.right => null,
    };
    if (under == null || under == _scrolledUnder || !mounted) return;
    setState(() => _scrolledUnder = under);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final colors = context.appColors;
    final ground =
        Scaffold.maybeOf(context)?.widget.backgroundColor ??
        Theme.of(context).scaffoldBackgroundColor;
    final ios = AppPlatform.resolve(context, widget.platform).isIos;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final Widget fill = ios
        ? ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: AppGlassTokens.blur,
                sigmaY: AppGlassTokens.blur,
              ),
              child: ColoredBox(color: ground.withValues(alpha: 0.82)),
            ),
          )
        : ColoredBox(color: ground);
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              key: const ValueKey<String>('scrolled-under-surface'),
              opacity: _scrolledUnder ? 1 : 0,
              duration: reduce ? Duration.zero : AppDurationTokens.fast,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(border: rowHairline(colors)),
                child: fill,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}
