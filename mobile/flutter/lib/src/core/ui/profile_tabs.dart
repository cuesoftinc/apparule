import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
/// strip: icon tabs under the header on a hairline, the selected one in full
/// ink with a 2 px underline across its whole tab. Each is a 48 px target
/// with hover, pressed and focus states.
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
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: Row(
        children: <Widget>[
          for (final tab in tabs)
            Expanded(
              child: AppTapArea(
                onPressed: () => onSelect(tab),
                radius: BorderRadius.zero,
                semanticLabel: tab.label(context.l10n),
                selected: tab == selected,
                builder: (context, state) => SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Icon(
                        tab.icon,
                        size: AppSpaceTokens.s24,
                        color: tab == selected
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                      if (tab == selected)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: AppSpaceTokens.s2,
                            color: colors.textPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
