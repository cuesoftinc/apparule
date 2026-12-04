import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/spring_badge.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Tab Bar` active axis (17:179 iOS, 36:496 Android): Feed,
/// Discover, Try On, Orders, Profile.
enum AppTab {
  feed(AppIcons.home, 'Feed'),
  discover(AppIcons.search, 'Discover'),
  tryOn(AppIcons.shirt, 'Try On'),
  orders(AppIcons.bag, 'Orders'),
  profile(AppIcons.user, 'Profile');

  const AppTab(this.icon, this.label);

  /// The Android glyph (iOS tabs are text only).
  final IconData icon;

  /// The visible and accessible name, exactly as Figma draws it.
  final String label;
}

/// AppTabBar — the Figma `Tab Bar` set. iOS: five text tabs with a 20 x 2
/// accent indicator above the active label. Android: five icon tabs in a
/// 64 x 32 pill (accent tint when active) over the label. [ordersBadge]
/// keeps the Orders count (spring pop) the app already had.
class AppTabBar extends StatelessWidget {
  const AppTabBar({
    required this.active,
    required this.onSelect,
    this.ordersBadge,
    this.platform,
    super.key,
  });

  final AppTab active;

  /// Tab tap handler (re-tapping the active tab is the consumer's
  /// pop-to-root concern).
  final ValueChanged<AppTab> onSelect;

  /// Orders count; none when null or 0.
  final int? ordersBadge;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;

    final tabs = Row(
      mainAxisAlignment: ios
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      children: <Widget>[
        for (final tab in AppTab.values)
          if (ios)
            _IosTab(
              tab: tab,
              active: tab == active,
              badge: tab == AppTab.orders ? ordersBadge : null,
              onTap: () => onSelect(tab),
            )
          else
            Expanded(
              child: _AndroidTab(
                tab: tab,
                active: tab == active,
                badge: tab == AppTab.orders ? ordersBadge : null,
                onTap: () => onSelect(tab),
              ),
            ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: ios
              ? const EdgeInsets.all(AppSpaceTokens.s8)
              : EdgeInsets.zero,
          child: tabs,
        ),
      ),
    );
  }
}

Semantics _tabSemantics({
  required AppTab tab,
  required bool active,
  required int? badge,
  required Widget child,
}) => Semantics(
  label: tab.label,
  // The count rides `value`, never the label.
  value: badge != null && badge > 0 ? '$badge new' : null,
  selected: active,
  button: true,
  excludeSemantics: true,
  child: child,
);

class _IosTab extends StatelessWidget {
  const _IosTab({
    required this.tab,
    required this.active,
    required this.badge,
    required this.onTap,
  });

  final AppTab tab;
  final bool active;
  final int? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.md);

    return _tabSemantics(
      tab: tab,
      active: active,
      badge: badge,
      child: AppPressable(
        onPressed: onTap,
        isButton: false,
        builder: (context, state) => SizedBox(
          width: 72,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s4,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 20,
                      height: 2,
                      decoration: BoxDecoration(
                        color: active ? colors.accentDefault : null,
                        borderRadius: BorderRadius.circular(radii.full),
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            tab.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: typography.label.copyWith(
                              color: active
                                  ? colors.accentPressed
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                        if (badge != null && badge! > 0) ...<Widget>[
                          const SizedBox(width: AppSpaceTokens.s4),
                          ExcludeSemantics(child: SpringBadge(count: badge!)),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              ...appControlOverlays(context, state, radius: radius),
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidTab extends StatelessWidget {
  const _AndroidTab({
    required this.tab,
    required this.active,
    required this.badge,
    required this.onTap,
  });

  final AppTab tab;
  final bool active;
  final int? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.lg);

    return _tabSemantics(
      tab: tab,
      active: active,
      badge: badge,
      child: AppPressable(
        onPressed: onTap,
        isButton: false,
        builder: (context, state) => Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpaceTokens.s12,
                bottom: AppSpaceTokens.s16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: <Widget>[
                      Container(
                        width: 64,
                        height: 32,
                        decoration: BoxDecoration(
                          color: active ? colors.accentTint : null,
                          borderRadius: BorderRadius.circular(radii.full),
                        ),
                        child: Icon(
                          tab.icon,
                          size: 24,
                          color: active
                              ? colors.accentPressed
                              : colors.textSecondary,
                        ),
                      ),
                      if (badge != null && badge! > 0)
                        Positioned(
                          top: -6,
                          right: 4,
                          child: ExcludeSemantics(
                            child: SpringBadge(count: badge!),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.label.copyWith(
                      color: active
                          ? colors.accentPressed
                          : colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            ...appControlOverlays(context, state, radius: radius),
          ],
        ),
      ),
    );
  }
}
