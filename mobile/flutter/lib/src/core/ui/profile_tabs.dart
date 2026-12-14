import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/tabs.dart';
import 'package:flutter/widgets.dart';

/// The Figma `Profile Tabs` Selected axis (527:5149).
enum ProfileTab {
  looks(AppIcons.tryOn),
  reels(AppIcons.play),
  reposts(AppIcons.repost),
  tagged(AppIcons.user),
  shop(AppIcons.bag),

  /// The viewer's own saved looks: opened from the Saved shortcut, never a tab.
  saved(AppIcons.bookmark);

  const ProfileTab(this.icon);

  final IconData icon;

  String label(AppLocalizations l10n) => switch (this) {
    ProfileTab.looks => l10n.uiAProfileTabLooks,
    reels => l10n.uiANavReels,
    ProfileTab.reposts => l10n.uiAProfileTabReposts,
    ProfileTab.tagged => l10n.uiAProfileTabTagged,
    ProfileTab.shop => l10n.uiAProfileTabShop,
    ProfileTab.saved => l10n.youShortcutSaved,
  };
}

/// ProfileTabs — the Figma `Profile Tabs` set (527:5149), as Instagram's
/// strip: [AppTabs] with each [ProfileTab]'s icon, the selected one with the
/// accent underline.
class ProfileTabs extends StatelessWidget {
  const ProfileTabs({
    required this.selected,
    required this.onSelect,
    this.tabs = ProfileTab.values,
    super.key,
  });

  final ProfileTab selected;
  final ValueChanged<ProfileTab> onSelect;
  final List<ProfileTab> tabs;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppTabs(
      items: <AppTabItem>[
        for (final tab in tabs)
          AppTabItem.icon(tab.icon, semanticLabel: tab.label(l10n)),
      ],
      selected: tabs.indexOf(selected),
      onSelect: (i) => onSelect(tabs[i]),
    );
  }
}
