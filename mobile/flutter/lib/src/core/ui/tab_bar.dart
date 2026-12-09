import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show LiquidGlassConfig, LiquidGlassContainer, PlatformVersion;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// The Figma `Tab Bar` Active axis (17:269): Home, Reels, Messages,
/// Discover, You (C43). Orders is no longer a tab.
enum AppTab {
  home(AppIcons.home, 'Home'),
  reels(AppIcons.reels, 'Reels'),
  messages(AppIcons.messages, 'Messages'),
  discover(AppIcons.discover, 'Discover'),
  you(AppIcons.user, 'You');

  const AppTab(this.icon, this.label);

  final IconData icon;

  /// The accessible name; the bar draws icons only.
  final String label;
}

/// AppTabBar — the Figma `Tab Bar` set (17:269). iOS: a floating glass pill
/// over the content, which shows through and around it (C61), the active tab
/// in a 64 x 42 accent-tint capsule; native Liquid Glass on iOS 26 and
/// later (C62). Android: a flat docked bar with a 56 x 32 accent-tint
/// indicator. The Messages icon carries a violet
/// dot when [messagesUnread]; the You tab shows the viewer's avatar.
class AppTabBar extends StatelessWidget {
  const AppTabBar({
    required this.active,
    required this.onSelect,
    this.tabs = AppTab.values,
    this.messagesUnread = false,
    this.youImage,
    this.youName = 'You',
    this.onMedia = false,
    this.platform,
    super.key,
  });

  final AppTab active;

  /// The tabs drawn, in [AppTab] order: Reels leaves while the deployment
  /// runs no Reels, and the pill closes up around the rest.
  final List<AppTab> tabs;

  /// Tab tap handler (re-tapping the active tab is the consumer's
  /// pop-to-root concern).
  final ValueChanged<AppTab> onSelect;
  final bool messagesUnread;
  final ImageProvider<Object>? youImage;
  final String youName;

  /// Over full-bleed media (the Reels tab): the media pill on iOS and the
  /// immersive surface on Android.
  final bool onMedia;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    // The side rail is the only navigation from medium up.
    if (context.windowClass.hasRail) return const SizedBox.shrink();
    final ios = AppPlatform.resolve(context, platform).isIos;
    return ios ? _IosBar(bar: this) : _AndroidBar(bar: this);
  }
}

class _IosBar extends StatelessWidget {
  const _IosBar({required this.bar});

  final AppTabBar bar;

  /// The Figma pill: 58 high, 68 x 50 tabs inside a 9 and 4 inset (358 wide
  /// with all five), 19 above the screen's bottom edge.
  static const double _tabWidth = 68;
  static const double _inset = 9;
  static const double _pillHeight = 58;
  static const double _bottomGap = 19;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    final native =
        defaultTargetPlatform == TargetPlatform.iOS &&
        PlatformVersion.isIOS26OrLater;
    final pillWidth = 2 * _inset + _tabWidth * bar.tabs.length;
    final items = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _inset, vertical: 4),
      child: Row(
        children: <Widget>[
          for (final tab in bar.tabs)
            Expanded(
              child: _TabItem(bar: bar, tab: tab, ios: true),
            ),
        ],
      ),
    );
    final pill = native
        // iOS 26: the system's Liquid Glass behind Apparule's own tab items
        // (C62); nothing is drawn under it, so the feed shows through and
        // around it (C61). The native view leaves the screen while a sheet
        // covers it, so no rim or shadow shows through the sheet's bottom.
        ? LiquidGlassContainer(
            config: const LiquidGlassConfig(interactive: true),
            child: SizedBox(
              width: pillWidth,
              height: _pillHeight,
              child: items,
            ),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colors.overlayShadow,
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bar.onMedia ? colors.mediaPill : colors.glassTint,
                    borderRadius: radius,
                    border: Border.all(color: colors.glassEdge),
                  ),
                  child: SizedBox(
                    width: pillWidth,
                    height: _pillHeight,
                    child: items,
                  ),
                ),
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: _bottomGap),
      child: Center(heightFactor: 1, child: pill),
    );
  }
}

class _AndroidBar extends StatelessWidget {
  const _AndroidBar({required this.bar});

  final AppTabBar bar;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bar.onMedia ? colors.bgImmersive : colors.bgSurface,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: <Widget>[
                for (final tab in bar.tabs)
                  Expanded(
                    child: _TabItem(bar: bar, tab: tab, ios: false),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.bar, required this.tab, required this.ios});

  final AppTabBar bar;
  final AppTab tab;
  final bool ios;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = tab == bar.active;
    final capsule = ios ? const Size(64, 42) : const Size(56, 32);
    final radius = BorderRadius.circular(context.appRadii.full);
    final ink = active ? colors.accentPressed : colors.textPrimary;
    final glyph = tab == AppTab.you
        ? Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? colors.accentDefault : colors.lineHairline,
              ),
            ),
            child: Avatar(
              name: bar.youName,
              size: AvatarSize.xs,
              image: bar.youImage,
            ),
          )
        : Icon(tab.icon, size: 24, color: ink);
    return Semantics(
      label: tab.label,
      value: tab == AppTab.messages && bar.messagesUnread ? 'unread' : null,
      selected: active,
      button: true,
      excludeSemantics: true,
      child: AppTapArea(
        onPressed: () => bar.onSelect(tab),
        radius: radius,
        isButton: false,
        excludeSemantics: false,
        dim: false,
        builder: (context, state) => SizedBox(
          height: ios ? 50 : 64,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  width: capsule.width,
                  height: capsule.height,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? colors.accentTint : null,
                    borderRadius: radius,
                  ),
                  child: glyph,
                ),
                if (tab == AppTab.messages && bar.messagesUnread)
                  Transform.translate(
                    offset: const Offset(8, -9),
                    child: ExcludeSemantics(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: colors.accentDefault,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ios ? colors.glassBar : colors.bgSurface,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
