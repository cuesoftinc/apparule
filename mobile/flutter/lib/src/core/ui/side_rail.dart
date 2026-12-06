import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show LiquidGlassConfig, LiquidGlassContainer, PlatformVersion;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

extension on AdaptiveDestination {
  IconData get icon => switch (this) {
    AdaptiveDestination.home => AppIcons.home,
    AdaptiveDestination.reels => AppIcons.reels,
    AdaptiveDestination.messages => AppIcons.messages,
    AdaptiveDestination.discover => AppIcons.discover,
    AdaptiveDestination.notifications => AppIcons.bell,
    AdaptiveDestination.create => AppIcons.plus,
    AdaptiveDestination.you => AppIcons.user,
  };

  String get label => switch (this) {
    AdaptiveDestination.home => 'Home',
    AdaptiveDestination.reels => 'Reels',
    AdaptiveDestination.messages => 'Messages',
    AdaptiveDestination.discover => 'Discover',
    AdaptiveDestination.notifications => 'Notifications',
    AdaptiveDestination.create => 'Create',
    AdaptiveDestination.you => 'You',
  };
}

/// AppSideRail — the Figma `Side Rail` (953:4585): seven labelled items,
/// Home, Reels, Messages, Discover, Notifications, Create, You. iOS: a 96
/// wide floating glass pill over the ground, native Liquid Glass on iOS 26
/// and later, with nothing drawn under it so content shows around it (C61,
/// C62). Android: a docked 96 dp Material 3 Expressive rail. The Messages
/// and Notifications items carry a violet dot when unread; the You item
/// shows the viewer's avatar.
class AppSideRail extends StatelessWidget {
  const AppSideRail({
    required this.active,
    required this.onSelect,
    this.messagesUnread = false,
    this.notificationsUnread = false,
    this.youImage,
    this.youName = 'You',
    this.onMedia = false,
    this.platform,
    super.key,
  });

  final AdaptiveDestination? active;
  final ValueChanged<AdaptiveDestination> onSelect;
  final bool messagesUnread;
  final bool notificationsUnread;
  final ImageProvider<Object>? youImage;
  final String youName;

  /// Over the dark immersive ground (Reels).
  final bool onMedia;
  final AppPlatform? platform;

  static const double itemHeight = 64;
  static const double _padding = 8;

  /// Seven items plus the padding above and below: 466 high.
  static const double height =
      itemHeight * 7 + _padding * 2 + 2;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    final items = Padding(
      padding: const EdgeInsets.symmetric(vertical: _padding),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          for (final item in AdaptiveDestination.values)
            _RailItem(rail: this, item: item, ios: ios),
        ],
      ),
    );
    return ios ? _IosRail(onMedia: onMedia, child: items) : _AndroidRail(
      onMedia: onMedia,
      child: items,
    );
  }
}

class _IosRail extends StatelessWidget {
  const _IosRail({required this.onMedia, required this.child});

  final bool onMedia;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(48);
    final native =
        defaultTargetPlatform == TargetPlatform.iOS &&
        PlatformVersion.isIOS26OrLater;
    final sized = SizedBox(
      width: AdaptiveMetrics.railWidth,
      height: AppSideRail.height,
      child: child,
    );
    final pill = native
        ? LiquidGlassContainer(
            config: const LiquidGlassConfig(interactive: true),
            child: sized,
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
                    color: onMedia ? colors.mediaPill : colors.glassTint,
                    borderRadius: radius,
                    border: Border.all(color: colors.glassEdge),
                  ),
                  child: sized,
                ),
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(left: AdaptiveMetrics.railInset),
      child: pill,
    );
  }
}

class _AndroidRail extends StatelessWidget {
  const _AndroidRail({required this.onMedia, required this.child});

  final bool onMedia;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: onMedia ? colors.bgImmersive : colors.bgSurface,
        border: Border(right: BorderSide(color: colors.lineHairline)),
      ),
      child: SizedBox(
        width: AdaptiveMetrics.railWidth,
        height: double.infinity,
        child: SafeArea(right: false, child: Center(child: child)),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({required this.rail, required this.item, required this.ios});

  final AppSideRail rail;
  final AdaptiveDestination item;
  final bool ios;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selected = item == rail.active;
    final capsule = BorderRadius.circular(context.appRadii.full);
    final ink = selected ? colors.accentPressed : colors.textPrimary;
    final dot =
        (item == AdaptiveDestination.messages && rail.messagesUnread) ||
        (item == AdaptiveDestination.notifications &&
            rail.notificationsUnread);
    final glyph = item == AdaptiveDestination.you
        ? Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? colors.accentDefault : colors.lineHairline,
              ),
            ),
            child: Avatar(
              name: rail.youName,
              size: AvatarSize.xs,
              image: rail.youImage,
            ),
          )
        : Icon(item.icon, size: 24, color: ink);
    return Semantics(
      label: item.label,
      value: dot ? 'unread' : null,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: AppTapArea(
        onPressed: () => rail.onSelect(item),
        radius: BorderRadius.circular(16),
        isButton: false,
        excludeSemantics: false,
        dim: false,
        builder: (context, state) => SizedBox(
          width: AdaptiveMetrics.railWidth,
          height: AppSideRail.itemHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: 56,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? colors.accentTint : null,
                      borderRadius: capsule,
                    ),
                    child: glyph,
                  ),
                  if (dot)
                    Positioned(
                      right: 12,
                      top: -2,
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
              const SizedBox(height: 2),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: context.appType.micro12.copyWith(
                    color: selected
                        ? colors.accentPressed
                        : colors.textSecondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
