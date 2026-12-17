import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart' show ButtonSize;
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The loading drawing of a profile: the loaded layout's geometry (86 px
/// avatar and three stats, name, bio and two 40 px buttons, the 48 px tab
/// strip, then the tile grid).
class ProfileHeaderSkeleton extends StatelessWidget {
  const ProfileHeaderSkeleton({
    this.shortcuts = false,
    this.meta = false,
    super.key,
  });

  /// The own profile also draws the You shortcuts row.
  final bool shortcuts;

  /// A designer's header also carries a meta line (city, lead time).
  final bool meta;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: ProfileHeaderBlockSkeleton(
            layout: profileHeaderLayout(context),
            meta: meta,
          ),
        ),
        if (shortcuts) const SliverToBoxAdapter(child: YouShortcutsSkeleton()),
        const SliverToBoxAdapter(child: ProfileTabsLoading()),
        const ProfileTilesSkeleton(),
      ],
    );
  }
}

/// The You shortcuts row's loading drawing: pills in the chips' 44 slot, on
/// the row's spacing.
class YouShortcutsSkeleton extends StatelessWidget {
  const YouShortcutsSkeleton({super.key});

  static const List<double> _widths = <double>[76, 76, 104];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppLayoutTokens.pageMargin,
      0,
      AppLayoutTokens.pageMargin,
      AppLayoutTokens.itemGap,
    ),
    child: Row(
      spacing: AppLayoutTokens.itemGap,
      children: <Widget>[
        for (final width in _widths)
          SizedBox(
            height: AppIconButton.touchTarget,
            child: Center(
              child: Skeleton.block(
                width: width,
                height: AppChip.faceHeight,
                round: true,
              ),
            ),
          ),
      ],
    ),
  );
}

/// The You tab's shortcuts (R15), one row of pills under the profile header:
/// Orders, Saved looks (a shopper's Looks tab is their saved looks), the
/// Try-On Vault and, for a designer, the Designer Studio.
class YouShortcuts extends StatelessWidget {
  const YouShortcuts({
    required this.designer,
    required this.onSaved,
    super.key,
  });

  final bool designer;

  /// Shows the saved looks (the Looks tab of a shopper's own profile).
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pills = <(String, VoidCallback)>[
      (
        l10n.youShortcutOrders,
        () => unawaited(const OrdersRoute().push<void>(context)),
      ),
      if (!designer) (l10n.youShortcutSaved, onSaved),
      (
        l10n.youShortcutVault,
        () => unawaited(const VaultRoute().push<void>(context)),
      ),
      if (designer)
        (
          l10n.youShortcutStudio,
          () => unawaited(const DesignerStudioRoute().push<void>(context)),
        ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        0,
        AppLayoutTokens.pageMargin,
        AppLayoutTokens.itemGap,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppLayoutTokens.itemGap,
        children: <Widget>[
          for (final (label, onTap) in pills)
            AppChip(label: label, onPressed: onTap),
        ],
      ),
    );
  }
}

/// The tabs row while a profile loads: the real tabs the deployment runs,
/// the first lit and none of them pressable, so the strip never changes
/// when the profile lands.
class ProfileTabsLoading extends ConsumerWidget {
  const ProfileTabsLoading({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ProfileTabs(
    selected: ProfileTab.looks,
    onSelect: (_) {},
    tabs: ref.watch(profileTabsProvider),
  );
}

/// The header's loading drawing alone: [ProfileHeader]'s own layout with a
/// bone where each part lands, the 86 ring, three stats, the name line, two
/// bio lines and two sm buttons, for the profile pane beside the looks or,
/// with [layout] inline, the tablet header across a page.
class ProfileHeaderBlockSkeleton extends StatelessWidget {
  const ProfileHeaderBlockSkeleton({
    this.layout = ProfileHeaderLayout.phone,
    this.meta = false,
    super.key,
  });

  final ProfileHeaderLayout layout;

  /// A designer's header carries a meta line under the bio.
  final bool meta;

  static const EdgeInsets _padding = EdgeInsets.fromLTRB(
    AppLayoutTokens.pageMargin,
    AppSpaceTokens.s12,
    AppLayoutTokens.pageMargin,
    AppLayoutTokens.itemGap,
  );

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final inline = layout == ProfileHeaderLayout.inline;
    const ring = Skeleton.block(
      width: 86,
      height: 86,
      round: true,
    );
    Widget stat() => const SizedBox(
      height: ProfileHeader.statHeight,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s2,
          children: <Widget>[
            _Slot(height: 20, child: Skeleton.block(width: 28, height: 14)),
            _Slot(height: 18, child: Skeleton.block(width: 56, height: 11)),
          ],
        ),
      ),
    );
    final stats = Row(
      mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
      spacing: inline ? AppSpaceTokens.s24 : 0,
      children: <Widget>[
        for (var i = 0; i < 3; i++)
          if (inline) stat() else Expanded(child: stat()),
      ],
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SkeletonText(style: type.name, width: 140),
        const SizedBox(height: AppSpaceTokens.s4),
        SkeletonText(style: type.body, width: inline ? 360 : null),
        if (!inline) SkeletonText(style: type.body, width: 200),
        if (meta) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s4),
          SkeletonText(style: type.caption, width: 120),
        ],
      ],
    );
    Widget button() => SkeletonButton(
      size: ButtonSize.sm,
      width: inline ? ProfileHeader.inlineButtonWidth : null,
    );
    final buttons = Row(
      mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
      spacing: AppLayoutTokens.itemGap,
      children: <Widget>[
        if (inline) button() else Expanded(child: button()),
        if (inline) button() else Expanded(child: button()),
      ],
    );
    if (inline) {
      return Padding(
        padding: _padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ring,
            const SizedBox(width: AppSpaceTokens.s24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  stats,
                  const SizedBox(height: AppLayoutTokens.itemGap),
                  text,
                  const SizedBox(height: AppLayoutTokens.blockGap),
                  buttons,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: _padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              ring,
              const SizedBox(width: AppSpaceTokens.s20),
              Expanded(child: stats),
            ],
          ),
          const SizedBox(height: AppLayoutTokens.itemGap),
          text,
          const SizedBox(height: AppLayoutTokens.blockGap),
          buttons,
        ],
      ),
    );
  }
}

/// A bone centred in a slot of [height].
class _Slot extends StatelessWidget {
  const _Slot({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(child: child),
  );
}

/// The header's layout on the page (not in the expanded panes): the phone
/// stack on a phone, the inline tablet header from medium up.
ProfileHeaderLayout profileHeaderLayout(BuildContext context) =>
    context.windowClass.isCompact
    ? ProfileHeaderLayout.phone
    : ProfileHeaderLayout.inline;

/// The link a shared profile carries.
String profileLink(String username) => profileShareLink(username);

/// Share Profile: the system share sheet, the link copied when none opens.
Future<void> shareProfile(BuildContext context, String username) async {
  final link = profileLink(username);
  final origin = shareOrigin(context);
  try {
    await SharePlus.instance.share(
      ShareParams(text: link, sharePositionOrigin: origin),
    );
  } on Object {
    await Clipboard.setData(ClipboardData(text: link));
  }
}

/// The header's "more" control: opens [entries] in a sheet.
class ProfileMoreButton extends StatelessWidget {
  const ProfileMoreButton({
    required this.title,
    required this.entries,
    super.key,
  });

  final String title;
  final List<ProfileMenuEntry> entries;

  @override
  Widget build(BuildContext context) => AppIconButton(
    icon: AppIcons.more,
    style: AppIconButtonStyle.bare,
    semanticLabel: context.l10n.storyMenuLabel,
    onPressed: () => Sheet.show<void>(
      context,
      title: title,
      child: Builder(
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final entry in entries)
              MenuItem(
                icon: entry.icon,
                label: entry.label,
                kind: entry.destructive
                    ? MenuItemKind.destructive
                    : MenuItemKind.defaultKind,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  entry.onPressed();
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// One row of a profile's more menu.
class ProfileMenuEntry {
  const ProfileMenuEntry(
    this.icon,
    this.label,
    this.onPressed, {
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// A danger row (Block).
  final bool destructive;
}

/// A profile on an expanded window (Figma Profile landscape, 127-464): the
/// bar and the header [block] in the pane on the left, the [tabs] over the
/// picture [grid] on the right. A null [block] or [grid] draws its loading
/// drawing.
class ProfilePanes extends StatelessWidget {
  const ProfilePanes({
    required this.header,
    required this.block,
    required this.tabs,
    required this.grid,
    this.shortcuts = false,
    this.banner,
    this.onRefresh,
    this.onNearEnd,
    super.key,
  });

  /// Pull to refresh of the grid's pane: re-reads the header and the tab.
  final Future<void> Function()? onRefresh;

  /// Asks for the grid's next page one screen before its end; null stops it.
  final VoidCallback? onNearEnd;

  /// The own profile's loading drawing also holds the You shortcuts row.
  final bool shortcuts;

  /// The row for items held for review, above the header block (own profile).
  final Widget? banner;

  final Widget header;
  final Widget? block;
  final Widget tabs;
  final Widget? grid;

  @override
  Widget build(BuildContext context) {
    final block = this.block;
    // A portrait window is taller than wide: a side pane would leave most of
    // the page empty, so the header sits over the tabs and the grid, which
    // take the whole width.
    if (!AdaptiveMetrics.isLandscape(context.windowSize)) {
      return SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            header,
            Expanded(
              // The tabs and the grid keep the rail's gap: the floating rail
              // must never sit on the first tile or the tab bar.
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: context.windowClass.hasRail
                      ? AdaptiveMetrics.railGap
                      : 0,
                ),
                child: AppRefreshScrollView(
                  screenInsets: false,
                  onRefresh: onRefresh,
                  onNearEnd: onNearEnd,
                  slivers: <Widget>[
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 520,
                          ),
                          child: block == null
                              ? Column(
                                  children: <Widget>[
                                    const ProfileHeaderBlockSkeleton(),
                                    if (shortcuts) const YouShortcutsSkeleton(),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[?banner, block],
                                ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(child: tabs),
                    grid ?? const ProfileTilesSkeleton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SplitPanes(
      primaryWidth: (width) => AdaptiveMetrics.profilePane,
      divider: false,
      primary: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            header,
            Expanded(
              child: block == null
                  ? Column(
                      children: <Widget>[
                        const ProfileHeaderBlockSkeleton(),
                        if (shortcuts) const YouShortcutsSkeleton(),
                      ],
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[?banner, block],
                      ),
                    ),
            ),
          ],
        ),
      ),
      secondary: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            tabs,
            Expanded(
              child: AppRefreshScrollView(
                screenInsets: false,
                onRefresh: onRefresh,
                onNearEnd: onNearEnd,
                slivers: <Widget>[grid ?? const ProfileTilesSkeleton()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
