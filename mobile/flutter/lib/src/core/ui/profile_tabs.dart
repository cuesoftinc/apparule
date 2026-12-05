import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/widgets.dart';

/// The Figma `Profile Tabs` Selected axis (527:5149).
enum ProfileTab {
  looks(AppIcons.tryOn, 'Looks'),
  reels(AppIcons.reels, 'Reels'),
  reposts(AppIcons.repost, 'Reposts'),
  tagged(AppIcons.user, 'Tagged');

  const ProfileTab(this.icon, this.label);

  final IconData icon;
  final String label;
}

/// ProfileTabs — the Figma `Profile Tabs` set (527:5149): four icon tabs
/// under the header, the selected one with a 2 px accent underline. Each is
/// a 48 px target with hover, pressed and focus states.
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
                semanticLabel: tab.label,
                selected: tab == selected,
                builder: (context, state) => SizedBox(
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Icon(
                        tab.icon,
                        size: 24,
                        color: tab == selected
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                      if (tab == selected)
                        Positioned(
                          bottom: 0,
                          child: Container(
                            width: 24,
                            height: 2,
                            color: colors.accentDefault,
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
