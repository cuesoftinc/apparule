import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show LiquidGlassConfig, LiquidGlassContainer, PlatformVersion;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// The bar's tabs (R6): Home, Discover, Measure in the centre, Reels, You.
/// Messages, Orders and Notifications are not tabs: Messages and
/// Notifications open from the top of Home, Orders from You.
enum AppTab {
  home(AppIcons.home, AppIcons.homeFilled),
  discover(AppIcons.discover, AppIcons.discoverFilled),
  measure(AppIcons.ruler, AppIcons.rulerFilled),
  reels(AppIcons.reels, AppIcons.reelsFilled),
  you(AppIcons.user, AppIcons.userFilled);

  const AppTab(this.icon, this.iconFilled);

  final IconData icon;

  /// The glyph drawn while the tab is active.
  final IconData iconFilled;

  /// The accessible name; the bar draws icons only.
  String label(AppLocalizations l10n) => switch (this) {
    AppTab.home => l10n.uiANavHome,
    AppTab.discover => l10n.uiANavDiscover,
    AppTab.measure => l10n.uiANavMeasure,
    reels => l10n.uiANavReels,
    AppTab.you => l10n.uiANavYou,
  };
}

/// AppTabBar — the Figma `Tab Bar` set (17:269). iOS: a floating glass pill
/// over the content, which shows through and around it (C61), the active tab
/// in a 64 x 42 accent-tint capsule; native Liquid Glass on iOS 26 and
/// later (C62). Android: the same pill, solid with a soft shadow and no
/// blur (R113), the content scrolling behind and around it. The You tab
/// shows the viewer's avatar.
class AppTabBar extends StatelessWidget {
  const AppTabBar({
    required this.active,
    required this.onSelect,
    this.tabs = AppTab.values,
    this.youImage,
    this.youName,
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
  final ImageProvider<Object>? youImage;
  final String? youName;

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
      padding: const EdgeInsets.symmetric(
        horizontal: _inset,
        vertical: AppSpaceTokens.s4,
      ),
      child: Row(
        children: <Widget>[
          for (final tab in bar.tabs)
            Expanded(
              child: _TabItem(bar: bar, tab: tab),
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

  /// The pill keeps this much clear at each side of the screen.
  static const double _sideGap = AppSpaceTokens.s16;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    // The iOS pill's 19 above the screen's edge, or the system bar's top
    // (gesture or buttons) when that is higher.
    final bottom = math.max(
      _IosBar._bottomGap,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    final natural = 2 * _IosBar._inset + _IosBar._tabWidth * bar.tabs.length;
    final width = math.min(
      natural,
      MediaQuery.sizeOf(context).width - 2 * _sideGap,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Center(
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bar.onMedia ? colors.bgImmersive : colors.bgSurface,
            borderRadius: radius,
            border: Border.all(color: colors.lineHairline),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.overlayShadow,
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SizedBox(
            width: width,
            height: _IosBar._pillHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _IosBar._inset,
                vertical: AppSpaceTokens.s4,
              ),
              child: Row(
                children: <Widget>[
                  for (final tab in bar.tabs)
                    Expanded(
                      child: _TabItem(bar: bar, tab: tab),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.bar, required this.tab});

  final AppTabBar bar;
  final AppTab tab;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = tab == bar.active;
    const capsule = Size(64, 42);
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
              name: bar.youName ?? context.l10n.uiANavYou,
              size: AvatarSize.xs,
              image: bar.youImage,
            ),
          )
        : Icon(active ? tab.iconFilled : tab.icon, size: 24, color: ink);
    return Semantics(
      label: tab.label(context.l10n),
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
          height: 50,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
