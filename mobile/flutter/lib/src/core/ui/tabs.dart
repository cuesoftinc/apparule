import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// One tab cell: a text label or an icon. [semanticLabel] names an icon cell
/// for assistive tech (a text cell reads its own label).
class AppTabItem {
  const AppTabItem.text(String this.label) : icon = null, semanticLabel = null;

  const AppTabItem.icon(IconData this.icon, {required this.semanticLabel})
    : label = null;

  final String? label;
  final IconData? icon;
  final String? semanticLabel;
}

/// How the tabs are laid out and underlined.
enum AppTabsStyle {
  /// The Figma `Profile Tabs` strip: cells share the width, 48 high on a
  /// hairline, the selected one with a 40 x 2 accent underline.
  strip,

  /// The Figma `Feed Tabs` row: text tabs centred side by side, 44 high with
  /// 10 px sides and a 24 x 3 accent bar under the selected label.
  feed,
}

/// AppTabs — the one tab row: [items] of icons or text, the [selected] one in
/// full ink with the accent underline, hover, pressed and focus on every
/// cell. [style] picks the strip (profile tabs, followers and following) or
/// the centred feed tabs (Following, For You).
class AppTabs extends StatelessWidget {
  const AppTabs({
    required this.items,
    required this.selected,
    required this.onSelect,
    this.style = AppTabsStyle.strip,
    super.key,
  });

  final List<AppTabItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final AppTabsStyle style;

  @override
  Widget build(BuildContext context) {
    final feed = style == AppTabsStyle.feed;
    final cells = <Widget>[
      for (var i = 0; i < items.length; i++)
        _wrap(
          feed,
          _TabCell(
            item: items[i],
            style: style,
            active: i == selected,
            onTap: () => onSelect(i),
          ),
        ),
    ];
    if (feed) {
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: cells);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.appColors.lineHairline),
        ),
      ),
      child: Row(children: cells),
    );
  }

  static Widget _wrap(bool feed, Widget cell) =>
      feed ? Flexible(child: cell) : Expanded(child: cell);
}

class _TabCell extends StatelessWidget {
  const _TabCell({
    required this.item,
    required this.style,
    required this.active,
    required this.onTap,
  });

  final AppTabItem item;
  final AppTabsStyle style;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final feed = style == AppTabsStyle.feed;
    final color = active ? colors.textPrimary : colors.textSecondary;
    final label = item.label;
    final Widget face = label == null
        ? Icon(item.icon, size: AppSpaceTokens.s24, color: color)
        : Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (feed || active ? type.bodyStrong : type.body).copyWith(
              color: color,
            ),
          );
    final radius = feed
        ? BorderRadius.circular(AppRadiusTokens.md)
        : BorderRadius.zero;
    return AppPressable(
      onPressed: onTap,
      semanticLabel: item.semanticLabel ?? label,
      selected: active,
      excludeSemantics: true,
      builder: (context, state) => SizedBox(
        height: feed ? 44 : 48,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            if (feed)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s10,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    face,
                    const SizedBox(height: AppSpaceTokens.s4),
                    _Underline(width: 24, height: 3, active: active),
                  ],
                ),
              )
            else ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                ),
                child: face,
              ),
              Positioned(
                bottom: 0,
                child: _Underline(width: 40, height: 2, active: active),
              ),
            ],
            ...appControlOverlays(context, state, radius: radius),
          ],
        ),
      ),
    );
  }
}

class _Underline extends StatelessWidget {
  const _Underline({
    required this.width,
    required this.height,
    required this.active,
  });

  final double width;
  final double height;
  final bool active;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: active ? context.appColors.accentDefault : null,
      borderRadius: BorderRadius.circular(context.appRadii.full),
    ),
  );
}
