import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show LiquidGlassContainer, PlatformVersion;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

extension on AdaptiveDestination {
  IconData get icon => switch (this) {
    AdaptiveDestination.home => AppIcons.home,
    AdaptiveDestination.reels => AppIcons.reels,
    AdaptiveDestination.messages => AppIcons.messages,
    AdaptiveDestination.discover => AppIcons.discover,
    AdaptiveDestination.measure => AppIcons.ruler,
    AdaptiveDestination.notifications => AppIcons.bell,
    AdaptiveDestination.create => AppIcons.plus,
    AdaptiveDestination.you => AppIcons.user,
  };

  /// The glyph drawn while the destination is active.
  IconData get iconFilled => switch (this) {
    AdaptiveDestination.home => AppIcons.homeFilled,
    AdaptiveDestination.reels => AppIcons.reelsFilled,
    AdaptiveDestination.messages => AppIcons.messagesFilled,
    AdaptiveDestination.discover => AppIcons.discoverFilled,
    AdaptiveDestination.measure => AppIcons.rulerFilled,
    AdaptiveDestination.notifications => AppIcons.bellFilled,
    AdaptiveDestination.create => AppIcons.plus,
    AdaptiveDestination.you => AppIcons.userFilled,
  };

  String label(AppLocalizations l10n) => switch (this) {
    AdaptiveDestination.home => l10n.uiANavHome,
    AdaptiveDestination.reels => l10n.uiANavReels,
    AdaptiveDestination.messages => l10n.uiANavMessages,
    AdaptiveDestination.discover => l10n.uiANavDiscover,
    AdaptiveDestination.measure => l10n.uiANavMeasure,
    AdaptiveDestination.notifications => l10n.uiANavNotifications,
    AdaptiveDestination.create => l10n.uiANavCreate,
    AdaptiveDestination.you => l10n.uiANavYou,
  };
}

/// AppSideRail — the Figma `Side Rail` (953:4585). iOS: a compact 72 wide
/// glass pill, icons only, floating over the ground and centred top to
/// bottom, native Liquid Glass on iOS 26 and later, with nothing drawn under
/// it so content shows around it (C61, C62). Android: a docked 96 dp
/// Material 3 Expressive rail with labels. Eight items, Home, Discover,
/// Measure, Reels, Messages, Notifications, Create, You; the active item
/// sits in a filled circle, Messages and Notifications carry a violet dot
/// when unread and the You item shows the viewer's avatar. Every item keeps its
/// accessible name.
class AppSideRail extends StatelessWidget {
  const AppSideRail({
    required this.active,
    required this.onSelect,
    this.onCreate,
    this.items = AdaptiveDestination.values,
    this.messagesUnread = false,
    this.notificationsUnread = false,
    this.youImage,
    this.youName,
    this.onMedia = false,
    this.platform,
    super.key,
  });

  final AdaptiveDestination? active;
  final ValueChanged<AdaptiveDestination> onSelect;

  /// Create with the plus's own context, so its menu opens beside it; while
  /// null Create goes to [onSelect] like the rest.
  final ValueChanged<BuildContext>? onCreate;

  void _press(BuildContext item, AdaptiveDestination destination) {
    final create = onCreate;
    if (destination == AdaptiveDestination.create && create != null) {
      create(item);
    } else {
      onSelect(destination);
    }
  }

  /// The items drawn, in [AdaptiveDestination] order: Reels leaves while the
  /// deployment runs no Reels, and the pill closes up around the rest.
  final List<AdaptiveDestination> items;
  final bool messagesUnread;
  final bool notificationsUnread;
  final ImageProvider<Object>? youImage;
  final String? youName;

  /// Over the dark immersive ground (Reels).
  final bool onMedia;
  final AppPlatform? platform;

  /// The Android item's height (icon capsule over its label).
  static const double androidItemHeight = 64;
  static const double _androidPadding = 8;

  /// The iOS pill's height: eight 58 items 56 apart inside 7 of edge and
  /// padding.
  static const double height = AdaptiveMetrics.railHeight;

  /// The iOS pill's height around [count] items.
  static double heightFor(int count) =>
      2 * AdaptiveMetrics.railPadding +
      (count - 1) * AdaptiveMetrics.railPitch +
      AdaptiveMetrics.railItem;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    if (!ios) {
      return _AndroidRail(
        onMedia: onMedia,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: _androidPadding),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (final item in items)
                _AndroidRailItem(rail: this, item: item),
            ],
          ),
        ),
      );
    }
    final column = Padding(
      padding: const EdgeInsets.all(AdaptiveMetrics.railPadding),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          for (final (index, item) in items.indexed)
            PositionedDirectional(
              start: 0,
              top: index * AdaptiveMetrics.railPitch,
              child: _RailItem(rail: this, item: item),
            ),
        ],
      ),
    );
    return _IosRail(
      onMedia: onMedia,
      height: heightFor(items.length),
      child: column,
    );
  }
}

class _IosRail extends StatelessWidget {
  const _IosRail({
    required this.onMedia,
    required this.height,
    required this.child,
  });

  final bool onMedia;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(AdaptiveMetrics.railWidth / 2);
    final native =
        defaultTargetPlatform == TargetPlatform.iOS &&
        PlatformVersion.isIOS26OrLater;
    final sized = SizedBox(
      width: AdaptiveMetrics.railWidth,
      height: height,
      child: child,
    );
    final pill = native
        ? LiquidGlassContainer(
            config: nativeGlassConfig(context),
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
      padding: const EdgeInsetsDirectional.only(
        start: AdaptiveMetrics.railInset,
      ),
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
    // The panel runs under a left cutout or bar; its items sit right of it.
    final inset = MediaQuery.paddingOf(context).left;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: onMedia ? colors.bgImmersive : colors.bgSurface,
        border: Border(right: BorderSide(color: colors.lineHairline)),
      ),
      child: SizedBox(
        width: AdaptiveMetrics.railWidthAndroid + inset,
        height: double.infinity,
        child: SafeArea(
          right: false,
          // The seven items scroll when a short window and its bars leave
          // less than their height.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({required this.rail, required this.item});

  final AppSideRail rail;
  final AdaptiveDestination item;

  static const double _dotSize = 12;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selected = item == rail.active;
    final ink = selected ? colors.accentPressed : colors.textPrimary;
    final dot =
        (item == AdaptiveDestination.messages && rail.messagesUnread) ||
        (item == AdaptiveDestination.notifications && rail.notificationsUnread);
    final glyph = item == AdaptiveDestination.you
        ? Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? colors.accentDefault : colors.lineHairline,
              ),
            ),
            child: Avatar(
              name: rail.youName ?? context.l10n.uiANavYou,
              size: AvatarSize.xs,
              image: rail.youImage,
            ),
          )
        : Icon(
            selected ? item.iconFilled : item.icon,
            size: AppIconTokens.md,
            color: ink,
          );
    return Semantics(
      label: item.label(context.l10n),
      value: dot ? context.l10n.uiANavUnread : null,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: AppTapArea(
        onPressed: () => rail._press(context, item),
        radius: BorderRadius.circular(AdaptiveMetrics.railItem / 2),
        isButton: false,
        excludeSemantics: false,
        dim: false,
        builder: (context, state) => SizedBox(
          width: AdaptiveMetrics.railItem,
          height: AdaptiveMetrics.railItem,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: AdaptiveMetrics.railItem,
                height: AdaptiveMetrics.railItem,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? colors.accentTint : null,
                  shape: BoxShape.circle,
                ),
                child: glyph,
              ),
              if (dot)
                PositionedDirectional(
                  start: 35,
                  top: 15,
                  child: ExcludeSemantics(
                    child: Container(
                      width: _dotSize,
                      height: _dotSize,
                      decoration: BoxDecoration(
                        color: colors.accentDefault,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.glassBar,
                          width: AppSpaceTokens.s2,
                        ),
                      ),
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

class _AndroidRailItem extends StatelessWidget {
  const _AndroidRailItem({required this.rail, required this.item});

  final AppSideRail rail;
  final AdaptiveDestination item;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selected = item == rail.active;
    final capsule = BorderRadius.circular(context.appRadii.full);
    final ink = selected ? colors.accentPressed : colors.textPrimary;
    final dot =
        (item == AdaptiveDestination.messages && rail.messagesUnread) ||
        (item == AdaptiveDestination.notifications && rail.notificationsUnread);
    final glyph = item == AdaptiveDestination.you
        ? Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? colors.accentDefault : colors.lineHairline,
              ),
            ),
            child: Avatar(
              name: rail.youName ?? context.l10n.uiANavYou,
              size: AvatarSize.xs,
              image: rail.youImage,
            ),
          )
        : Icon(
            selected ? item.iconFilled : item.icon,
            size: AppIconTokens.md,
            color: ink,
          );
    return Semantics(
      label: item.label(context.l10n),
      value: dot ? context.l10n.uiANavUnread : null,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: AppTapArea(
        onPressed: () => rail._press(context, item),
        radius: BorderRadius.circular(AppRadiusTokens.lg),
        isButton: false,
        excludeSemantics: false,
        dim: false,
        builder: (context, state) => SizedBox(
          width: AdaptiveMetrics.railWidthAndroid,
          height: AppSideRail.androidItemHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: 56,
                    height: AppSpaceTokens.s32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? colors.accentTint : null,
                      borderRadius: capsule,
                    ),
                    child: glyph,
                  ),
                  if (dot)
                    PositionedDirectional(
                      end: AppSpaceTokens.s12,
                      top: -AppSpaceTokens.s2,
                      child: ExcludeSemantics(
                        child: Container(
                          width: AppSpaceTokens.s12,
                          height: AppSpaceTokens.s12,
                          decoration: BoxDecoration(
                            color: colors.accentDefault,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.bgSurface,
                              width: AppSpaceTokens.s2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpaceTokens.s2),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: Text(
                  item.label(context.l10n),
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
