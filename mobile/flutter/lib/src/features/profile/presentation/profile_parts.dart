import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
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
  const ProfileHeaderSkeleton({this.shortcuts = false, super.key});

  /// The own profile also draws the You shortcuts row.
  final bool shortcuts;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: ProfileHeaderBlockSkeleton(
            layout: profileHeaderLayout(context),
          ),
        ),
        if (shortcuts) const SliverToBoxAdapter(child: YouShortcutsSkeleton()),
        const SliverToBoxAdapter(child: ProfileTabsLoading()),
        const ProfileTilesSkeleton(),
      ],
    );
  }
}

/// The You shortcuts row's loading drawing: its pills' height and spacing.
class YouShortcutsSkeleton extends StatelessWidget {
  const YouShortcutsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(
      AppLayoutTokens.pageMargin,
      0,
      AppLayoutTokens.pageMargin,
      AppLayoutTokens.itemGap,
    ),
    child: Row(
      spacing: AppLayoutTokens.itemGap,
      children: <Widget>[
        Skeleton.block(width: 76, height: 32, radius: 16),
        Skeleton.block(width: 76, height: 32, radius: 16),
        Skeleton.block(width: 104, height: 32, radius: 16),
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

/// The header's loading drawing alone (avatar and three stats, name, bio and
/// two buttons), for the profile pane beside the looks or, with [layout]
/// inline, the tablet header across a page.
class ProfileHeaderBlockSkeleton extends StatelessWidget {
  const ProfileHeaderBlockSkeleton({
    this.layout = ProfileHeaderLayout.phone,
    super.key,
  });

  final ProfileHeaderLayout layout;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.fromLTRB(
      AppLayoutTokens.pageMargin,
      AppSpaceTokens.s12,
      AppLayoutTokens.pageMargin,
      AppLayoutTokens.itemGap,
    );
    if (layout == ProfileHeaderLayout.inline) {
      return const Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Skeleton.block(width: 86, height: 86, round: true),
            SizedBox(width: AppSpaceTokens.s24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    spacing: AppSpaceTokens.s24,
                    children: <Widget>[
                      Skeleton.block(width: 56, height: 36),
                      Skeleton.block(width: 56, height: 36),
                      Skeleton.block(width: 56, height: 36),
                    ],
                  ),
                  SizedBox(height: AppLayoutTokens.itemGap),
                  Skeleton.block(width: 140, height: 16),
                  SizedBox(height: AppSpaceTokens.s8),
                  Skeleton.block(width: 260, height: 14),
                  SizedBox(height: AppLayoutTokens.blockGap),
                  Row(
                    spacing: AppLayoutTokens.itemGap,
                    children: <Widget>[
                      Skeleton.block(width: 160, height: 40),
                      Skeleton.block(width: 160, height: 40),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return const Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Skeleton.block(width: 86, height: 86, round: true),
              SizedBox(width: AppSpaceTokens.s20),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    Skeleton.block(width: 56, height: 36),
                    Skeleton.block(width: 56, height: 36),
                    Skeleton.block(width: 56, height: 36),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: AppLayoutTokens.itemGap),
          Skeleton.block(width: 140, height: 16),
          SizedBox(height: AppSpaceTokens.s8),
          Skeleton.block(width: 260, height: 14),
          SizedBox(height: AppLayoutTokens.blockGap),
          Row(
            children: <Widget>[
              Expanded(child: Skeleton.block(width: 0, height: 40)),
              SizedBox(width: AppLayoutTokens.itemGap),
              Expanded(child: Skeleton.block(width: 0, height: 40)),
            ],
          ),
        ],
      ),
    );
  }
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

/// The tab bar a profile screen draws under itself where it sits outside the
/// shell (another account's profile): no tab lit, each goes to its tab.
class ProfileShellBar extends ConsumerWidget {
  const ProfileShellBar({
    required this.youImage,
    required this.youName,
    this.platform,
    super.key,
  });

  final ImageProvider<Object>? youImage;
  final String youName;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppTabBar(
    active: null,
    tabs: ref.watch(shellTabsProvider),
    youImage: youImage,
    youName: youName,
    platform: platform,
    onSelect: (tab) => switch (tab) {
      AppTab.home => const HomeRoute().go(context),
      AppTab.discover => const ExploreRoute().go(context),
      AppTab.measure => const MeasureRoute().go(context),
      AppTab.reels => const ReelsRoute().go(context),
      AppTab.you => const ProfileRoute().go(context),
    },
  );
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
