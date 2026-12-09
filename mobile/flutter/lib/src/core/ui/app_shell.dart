import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The persistent five-tab shell: Home, Reels, Messages, Discover, You
/// (Figma `Tab Bar`, C43), hosting the StatefulShellRoute's branch
/// navigators over [AppTabBar]. Branch order equals [AppTab] order. On iOS
/// the body extends behind the floating glass pill (C42).
class AppShell extends StatelessWidget {
  const AppShell({
    required this.navigationShell,
    this.tabs = AppTab.values,
    this.messagesUnread = false,
    this.youImage,
    this.youName = 'You',
    this.platform,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  /// The tabs the bar draws; a branch with no tab is still reachable by a
  /// link, which lands on its own quiet state.
  final List<AppTab> tabs;

  /// Unread messages and unread order notifications dot the Messages tab.
  final bool messagesUnread;
  final ImageProvider<Object>? youImage;
  final String youName;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    final active = AppTab.values[navigationShell.currentIndex];
    final onMedia = active == AppTab.reels;
    final bar = AppTabBar(
      active: active,
      tabs: tabs,
      messagesUnread: messagesUnread,
      youImage: youImage,
      youName: youName,
      onMedia: onMedia,
      platform: platform,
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
    return Scaffold(
      // Reels keeps its player at size under the keyboard; its comments
      // panel lifts its own composer.
      resizeToAvoidBottomInset: !(rail && onMedia),
      extendBody: ios && !rail,
      body: navigationShell,
      // Reels is always drawn on its dark immersive ground, in Light too.
      bottomNavigationBar: rail
          ? null
          : onMedia
          ? Theme(data: AppTheme.dark(), child: bar)
          : bar,
    );
  }
}
