import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
/// (glass/bar, hairline, Glass/Elevation) over a surface fade, the active
/// tab in a 64 x 42 accent-tint capsule. Android: a flat docked bar with a
/// 56 x 32 accent-tint indicator (C42). The Messages icon carries a violet
/// dot when [messagesUnread]; the You tab shows the viewer's avatar.
class AppTabBar extends StatelessWidget {
  const AppTabBar({
    required this.active,
    required this.onSelect,
    this.messagesUnread = false,
    this.youImage,
    this.youName = 'You',
    this.platform,
    super.key,
  });

  final AppTab active;

  /// Tab tap handler (re-tapping the active tab is the consumer's
  /// pop-to-root concern).
  final ValueChanged<AppTab> onSelect;
  final bool messagesUnread;
  final ImageProvider<Object>? youImage;
  final String youName;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    return ios ? _IosBar(bar: this) : _AndroidBar(bar: this);
  }
}

class _IosBar extends StatelessWidget {
  const _IosBar({required this.bar});

  final AppTabBar bar;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final radius = BorderRadius.circular(context.appRadii.full);
    return SizedBox(
      height: 24 + 58 + (bottom > 19 ? bottom : 19),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const <double>[0, 0.24, 1],
                  colors: <Color>[
                    colors.bgSurfaceClear,
                    colors.bgSurface,
                    colors.bgSurface,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 24,
            child: Center(
              child: Container(
                width: 358,
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: colors.overlayShadow,
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.glassBar.withValues(alpha: 0.92),
                        borderRadius: radius,
                        border: Border.all(color: colors.lineHairline),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Row(
                          children: <Widget>[
                            for (final tab in AppTab.values)
                              Expanded(
                                child: _TabItem(bar: bar, tab: tab, ios: true),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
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
        color: colors.bgSurface,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: <Widget>[
              for (final tab in AppTab.values)
                Expanded(
                  child: _TabItem(bar: bar, tab: tab, ios: false),
                ),
            ],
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
                  Positioned(
                    top: ios ? 3 : -1,
                    right: ios ? 12 : 8,
                    child: ExcludeSemantics(
                      child: Container(
                        width: 12,
                        height: 12,
                        alignment: Alignment.center,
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
