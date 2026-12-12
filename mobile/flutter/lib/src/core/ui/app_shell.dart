import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The persistent five-tab shell: Home, Discover, Measure, Reels, You
/// (R6; Figma `Tab Bar`, C43), hosting the StatefulShellRoute's branch
/// navigators over [AppTabBar]. Branch order equals [AppTab] order. The body
/// extends behind the floating pill on both platforms (C42, R113).
///
/// The shell owns the one [BarScrollController] the tab screens' scrollers
/// report into: the screen's top bar hides on scroll down and floats back,
/// and the iOS tab bar tightens and returns; a tab change shows both. The
/// shell also listens above the branches, so every scrolling tab screen
/// (Measure, Reels' pages) drives the tab bar, not only the ones with a top
/// bar.
class AppShell extends StatefulWidget {
  const AppShell({
    required this.navigationShell,
    this.tabs = AppTab.values,
    this.youImage,
    this.youName,
    this.platform,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  /// The tabs the bar draws; a branch with no tab is still reachable by a
  /// link, which lands on its own quiet state.
  final List<AppTab> tabs;

  final ImageProvider<Object>? youImage;
  final String? youName;
  final AppPlatform? platform;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with TickerProviderStateMixin {
  late final BarScrollController _scroll = BarScrollController(vsync: this);

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationShell.currentIndex !=
        widget.navigationShell.currentIndex) {
      _scroll.reset();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final active = AppTab.values[navigationShell.currentIndex];
    final onMedia = active == AppTab.reels;
    final bar = AppTabBar(
      active: active,
      tabs: widget.tabs,
      youImage: widget.youImage,
      youName: widget.youName,
      onMedia: onMedia,
      platform: widget.platform,
      onSelect: (tab) {
        final branch = tab.index;
        navigationShell.goBranch(
          branch,
          // Re-tapping the active tab pops that branch back to its root.
          initialLocation: branch == navigationShell.currentIndex,
        );
      },
    );
    // From medium up the side rail replaces the bottom bar.
    final rail = context.windowClass.hasRail;
    _scroll.reduceMotion = MediaQuery.disableAnimationsOf(context);
    return BarScrollScope(
      controller: _scroll,
      child: Scaffold(
        // Reels keeps its player at size under the keyboard; its comments
        // panel lifts its own composer.
        resizeToAvoidBottomInset: !(rail && onMedia),
        extendBody: !rail,
        body: BarScrollListener(controller: _scroll, child: navigationShell),
        // Reels is always drawn on its dark immersive ground, in Light too.
        bottomNavigationBar: rail
            ? null
            : onMedia
            ? Theme(data: AppTheme.dark(), child: bar)
            : bar,
      ),
    );
  }
}
