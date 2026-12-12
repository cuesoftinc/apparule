import 'dart:math' as math;

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppScreen — the one screen frame: the ground (or [surface], or a
/// [background] of its own), the [AppHeader] (large title with eyebrow,
/// heading and subtitle, or inline), the [body] and the floating bars.
///
/// [actions] become a `FloatingActionBar` and [bottomBar] (a composer) is
/// drawn as given; both float over the bottom edge through a
/// `FloatingBarHost`. A body whose scrollers pad with `appScrollPadding`
/// read inside the body (a `Builder` under [body]) runs the full height
/// under the bar and stops its last row clear of it; any other body ends
/// above the bar.
///
/// When the body is one vertical scroller that pads for the header
/// (`appScrollPadding`), starts at its edge and has more to show than fits,
/// the header floats over it: it hides as the list scrolls down, floats back
/// as it scrolls up and is always shown at the top, and the body gets its
/// height as the top inset. Any other body (a form in a column, a list under
/// a row of chips, a list that does not pad) keeps the header docked above
/// it. [hideHeaderOnScroll] false keeps it docked for a screen that needs a
/// fixed header.
class AppScreen extends StatefulWidget {
  const AppScreen({
    required this.body,
    this.title,
    this.eyebrow,
    this.heading,
    this.subtitle,
    this.onBack,
    this.backLabel,
    this.headerAction,
    this.headerActionWidth = 80,
    this.actions = const <Widget>[],
    this.bottomBar,
    this.surface = false,
    this.background,
    this.hideHeaderOnScroll = true,
    this.platform,
    super.key,
  });

  /// The content under the header.
  final Widget body;

  /// The bar title when [heading] is null.
  final String? title;
  final String? eyebrow;

  /// The bar title; with [eyebrow] or [subtitle] a page lead sits under it.
  final String? heading;
  final String? subtitle;

  /// The back button; left out when the screen is drawn as a detail pane.
  final VoidCallback? onBack;
  final String? backLabel;

  /// The header action slot, usually an `AppHeaderAction`.
  final Widget? headerAction;

  /// The inline header's side slots grow to this when a text action is longer
  /// than 80 px.
  final double headerActionWidth;

  /// Buttons in a `FloatingActionBar` over the foot of the body.
  final List<Widget> actions;

  /// A custom floating bar (for example a composer) instead of [actions].
  final Widget? bottomBar;

  /// The Settings frames draw on the Surface fill, not the Ground.
  final bool surface;

  /// A ground of its own, over [surface] and the page ground.
  final Color? background;

  /// Hide the header on scroll down and bring it back on scroll up.
  final bool hideHeaderOnScroll;
  final AppPlatform? platform;

  @override
  State<AppScreen> createState() => _AppScreenState();
}

enum _Slot { body, header }

class _AppScreenState extends State<AppScreen> with TickerProviderStateMixin {
  late final BarScrollController _bar = BarScrollController(vsync: this);
  final GlobalKey _bodyKey = GlobalKey();
  double _headerHeight = 0;

  /// The header floats over the body (the body is a scroller that starts at
  /// the header's edge); otherwise it is docked above the body.
  bool _floating = false;

  /// A scroller in the body pads for the header and the bars (it read
  /// `AppScreenInset`).
  bool _scrollerPads = false;

  @override
  void didUpdateWidget(AppScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.body.runtimeType != widget.body.runtimeType ||
        oldWidget.body.key != widget.body.key;
    if (changed) _scrollerPads = false;
    if (changed || !widget.hideHeaderOnScroll) _floating = false;
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  void _measured(double height) {
    if (height == _headerHeight) return;
    _headerHeight = height;
    _later(() {});
  }

  void _readByScroller() {
    if (_scrollerPads) return;
    _scrollerPads = true;
    _later(() {});
  }

  void _later(VoidCallback change) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(change);
    });
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (!widget.hideHeaderOnScroll ||
        n.depth != 0 ||
        n.metrics.axis != Axis.vertical) {
      return false;
    }
    final body = _bodyKey.currentContext?.findRenderObject();
    final scroller = n.context.findRenderObject();
    final position = Scrollable.maybeOf(n.context)?.position;
    final moves =
        _scrollerPads &&
        n.metrics.maxScrollExtent > 0 &&
        position != null &&
        position.physics.shouldAcceptUserOffset(position);
    final fills =
        moves &&
        body is RenderBox &&
        scroller is RenderBox &&
        body.hasSize &&
        scroller.hasSize &&
        (scroller.localToGlobal(Offset.zero).dy -
                    body.localToGlobal(Offset.zero).dy)
                .abs() <
            1;
    if (fills != _floating) {
      _later(() {
        _floating = fills;
        _bar.show();
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final ground =
        widget.background ??
        (widget.surface ? colors.bgSurface : context.pageGround);
    final bars = widget.bottomBar != null || widget.actions.isNotEmpty;
    final top = _floating ? _headerHeight : 0.0;

    Widget header = ColoredBox(
      color: ground,
      child: AppHeader(
        style: widget.heading == null
            ? AppHeaderStyle.inline
            : AppHeaderStyle.largeTitle,
        title: widget.title,
        eyebrow: widget.eyebrow,
        heading: widget.heading,
        subtitle: widget.subtitle,
        onBack: PaneBack.inPane(context) ? null : widget.onBack,
        backLabel: widget.backLabel,
        trailing: widget.headerAction,
        trailingWidth: widget.headerActionWidth,
        platform: widget.platform,
      ),
    );
    if (_floating) {
      header = HideOnScrollBar(
        controller: _bar,
        extent: math.max(_headerHeight, AppScrollTokens.hideDistance),
        child: header,
      );
    }

    Widget body = AppScreenInset(
      top: top,
      onRead: _readByScroller,
      child: _TopInset(
        top: top,
        child: _BottomDock(docked: bars && !_scrollerPads, child: widget.body),
      ),
    );
    if (bars) body = KeyboardFit(child: body);
    body = KeyedSubtree(
      key: _bodyKey,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: BarScrollListener(controller: _bar, child: body),
      ),
    );

    Widget frame = CustomMultiChildLayout(
      delegate: _FrameLayout(docked: !_floating, onHeader: _measured),
      children: <Widget>[
        LayoutId(id: _Slot.body, child: body),
        LayoutId(id: _Slot.header, child: header),
      ],
    );
    if (bars) {
      frame = FloatingBarHost(
        body: frame,
        bar: widget.bottomBar ?? FloatingActionBar(actions: widget.actions),
      );
    }
    return Scaffold(
      backgroundColor: ground,
      resizeToAvoidBottomInset: !bars,
      body: SafeArea(bottom: false, child: frame),
    );
  }
}

/// Lays the header over the top of the body, and the body below it (docked)
/// or the full height under it (floating).
class _FrameLayout extends MultiChildLayoutDelegate {
  _FrameLayout({required this.docked, required this.onHeader});

  final bool docked;
  final ValueChanged<double> onHeader;

  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _Slot.header,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: size.height,
      ),
    );
    positionChild(_Slot.header, Offset.zero);
    final top = docked ? header.height : 0.0;
    layoutChild(
      _Slot.body,
      BoxConstraints.tight(Size(size.width, math.max(0, size.height - top))),
    );
    positionChild(_Slot.body, Offset(0, top));
    onHeader(header.height);
  }

  @override
  bool shouldRelayout(_FrameLayout oldDelegate) => oldDelegate.docked != docked;
}

/// A body whose scrollers do not pad for the floating bar (they read no
/// `AppScreenInset`) ends above the bar, as a pinned bar would; one that pads
/// runs under it.
class _BottomDock extends StatelessWidget {
  const _BottomDock({required this.docked, required this.child});

  final bool docked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: docked ? media.padding.bottom : 0),
      child: MediaQuery(
        data: docked
            ? media.copyWith(padding: media.padding.copyWith(bottom: 0))
            : media,
        child: child,
      ),
    );
  }
}

/// Hands the body the header's height as its top padding while the header
/// floats over it (a list that sets no padding of its own takes it).
class _TopInset extends StatelessWidget {
  const _TopInset({required this.top, required this.child});

  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: top > 0 ? top : null),
      ),
      child: child,
    );
  }
}

/// AppLoadFailed — the error state of a screen: a quiet alert glyph, one
/// line and a secondary retry button, centred in the body.
class AppLoadFailed extends StatelessWidget {
  const AppLoadFailed({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    super.key,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
          vertical: AppLayoutTokens.sectionGap,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppLayoutTokens.itemGap,
          children: <Widget>[
            Icon(
              AppIcons.alert,
              size: AppIconTokens.lg,
              color: colors.stateDanger,
            ),
            Text(
              message,
              textAlign: TextAlign.center,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            Button(
              label: retryLabel,
              kind: ButtonKind.secondary,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// AppBone — a shimmering placeholder block of a known [height], so a loading
/// state can mirror the loaded layout.
class AppBone extends StatelessWidget {
  const AppBone({
    required this.height,
    this.width,
    this.circle = false,
    super.key,
  });

  final double height;
  final double? width;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? radii.full : radii.lg),
      child: SizedBox(height: height, width: width, child: const Skeleton()),
    );
  }
}
