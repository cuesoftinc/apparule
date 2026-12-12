import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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

/// AppTabBar — the Figma `Tab Bar` set (17:269): one floating pill on
/// [FloatingGlass], the same on both platforms, over content that shows
/// through and around it (C61). iOS: glass, native Liquid Glass on iOS 26 and
/// later (C62), tightening while the list scrolls down and returning on
/// scroll up, on every tab including Reels, as iPhone Instagram's does
/// ([BarScrollScope]). Android: solid with a soft shadow and no blur, the
/// same size and place, never tightening (R113). The active tab sits in an
/// accent-tint capsule; the You tab shows the viewer's avatar.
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

  /// The lit tab; null lights none (another account's profile).
  final AppTab? active;

  /// The tabs drawn, in [AppTab] order: Reels leaves while the deployment
  /// runs no Reels, and the pill closes up around the rest.
  final List<AppTab> tabs;

  /// Tab tap handler (re-tapping the active tab is the consumer's
  /// pop-to-root concern).
  final ValueChanged<AppTab> onSelect;
  final ImageProvider<Object>? youImage;
  final String? youName;

  /// Over full-bleed media (the Reels tab): the media glass on iOS and the
  /// immersive surface on Android.
  final bool onMedia;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    // The side rail is the only navigation from medium up.
    if (context.windowClass.hasRail) return const SizedBox.shrink();
    final ios = AppPlatform.resolve(context, platform).isIos;
    final scroll = ios ? BarScrollScope.maybeOf(context) : null;
    return Padding(
      padding: EdgeInsets.only(bottom: floatingBarRestOffset(context)),
      child: Center(
        heightFactor: 1,
        child: scroll == null
            ? _pill(context, 0)
            : ListenableBuilder(
                listenable: scroll,
                builder: (context, _) => _pill(context, scroll.shrunk),
              ),
      ),
    );
  }

  /// The pill at [shrunk] 0 (full) to 1 (tightened). iOS: 358 x 60 on a 402
  /// window, 22 from the sides and the bottom, 24 icons; tightened it is 0.84
  /// as wide and as high, with 20 icons, on the same centre line (measured on
  /// iPhone Instagram). Android keeps its size.
  Widget _pill(BuildContext context, double shrunk) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    final margin = ios
        ? AppLayoutTokens.barMarginIos
        : AppLayoutTokens.barMargin;
    final itemWidth = ios
        ? AppSpaceTokens.s64 + AppSpaceTokens.s8
        : AppLayoutTokens.barItemWidth;
    final fullWidth = math.min(
      2 * AppLayoutTokens.barInset + itemWidth * tabs.length,
      MediaQuery.sizeOf(context).width - 2 * margin,
    );
    final t = ios ? shrunk : 0.0;
    final width = fullWidth * (1 - t * (1 - AppScrollTokens.shrinkWidthScale));
    final height =
        AppLayoutTokens.barHeight *
        (1 - t * (1 - AppScrollTokens.shrinkHeightScale));
    final iconSize =
        (ios ? AppIconTokens.tabIos : AppIconTokens.md) *
        (1 - t * (1 - AppScrollTokens.shrinkIconScale));
    return SizedBox(
      height: AppLayoutTokens.barHeight,
      child: Center(
        child: FloatingGlass(
          media: onMedia,
          native: true,
          platform: platform,
          child: SizedBox(
            width: width,
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: ios
                    ? width * AppLayoutTokens.barPadRatioIos
                    : AppLayoutTokens.barInset,
              ),
              child: Row(
                children: <Widget>[
                  for (final tab in tabs)
                    Expanded(
                      child: _TabItem(
                        bar: this,
                        tab: tab,
                        iconSize: iconSize,
                        height: height,
                        capsuleWidth: ios
                            ? width * AppLayoutTokens.barCapsuleRatioIos
                            : null,
                      ),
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
  const _TabItem({
    required this.bar,
    required this.tab,
    required this.iconSize,
    required this.height,
    required this.capsuleWidth,
  });

  final AppTabBar bar;
  final AppTab tab;
  final double iconSize;

  /// The pill's height now; the touch target is all of it.
  final double height;

  /// The active capsule's width: on iOS wider than the tab's slot, as
  /// Instagram draws it; null fills the slot.
  final double? capsuleWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = tab == bar.active;
    final capsuleHeight = capsuleWidth == null
        ? height - 2 * AppSpaceTokens.s6
        : height * AppLayoutTokens.barCapsuleHeightRatioIos;
    final radius = BorderRadius.circular(context.appRadii.full);
    final ink = active ? colors.accentPressed : colors.textPrimary;
    final icon = active ? tab.iconFilled : tab.icon;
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
              size: AvatarSize.s32,
              image: bar.youImage,
            ),
          )
        : Icon(icon, size: iconSize, color: ink);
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
        builder: (context, state) => Center(
          child: OverflowBox(
            maxWidth: capsuleWidth,
            child: Container(
              width: capsuleWidth ?? double.infinity,
              height: capsuleHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? colors.accentTint : null,
                borderRadius: radius,
              ),
              child: glyph,
            ),
          ),
        ),
      ),
    );
  }
}
