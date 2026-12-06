import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The loading drawing of a profile: the loaded layout's geometry (72 px
/// avatar and three stats, name, bio and two 44 px buttons, the 48 px tab
/// strip, then the tile grid).
class ProfileHeaderSkeleton extends StatelessWidget {
  const ProfileHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              AppSpaceTokens.s12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Skeleton.block(width: 72, height: 72, round: true),
                    const SizedBox(width: AppSpaceTokens.s20),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: <Widget>[
                          for (var i = 0; i < 3; i++)
                            const Skeleton.block(width: 56, height: 36),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                const Skeleton.block(width: 140, height: 16),
                const SizedBox(height: AppSpaceTokens.s8),
                const Skeleton.block(width: 260, height: 14),
                const SizedBox(height: AppSpaceTokens.s12),
                const Row(
                  children: <Widget>[
                    Expanded(child: Skeleton.block(width: 0, height: 44)),
                    SizedBox(width: AppSpaceTokens.s8),
                    Expanded(child: Skeleton.block(width: 0, height: 44)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 48)),
        const ProfileTilesSkeleton(),
      ],
    );
  }
}

/// The link a shared profile carries.
String profileLink(String username) =>
    'https://apparule.cuesoft.io/profile/$username';

/// Share Profile: the system share sheet, the link copied when none opens.
Future<void> shareProfile(BuildContext context, String username) async {
  final link = profileLink(username);
  try {
    await SharePlus.instance.share(ShareParams(text: link));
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
    semanticLabel: 'More',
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
  const ProfileMenuEntry(this.icon, this.label, this.onPressed);

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

/// The tab bar a profile screen draws under itself where it sits outside the
/// shell (another account's profile): the You tab lit, the others go to
/// their tab.
class ProfileShellBar extends StatelessWidget {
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
  Widget build(BuildContext context) => AppTabBar(
    active: AppTab.you,
    youImage: youImage,
    youName: youName,
    platform: platform,
    onSelect: (tab) => switch (tab) {
      AppTab.home => const HomeRoute().go(context),
      AppTab.reels => const ReelsRoute().go(context),
      AppTab.messages => const MessagesRoute().go(context),
      AppTab.discover => const ExploreRoute().go(context),
      AppTab.you => const ProfileRoute().go(context),
    },
  );
}
