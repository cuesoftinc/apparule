import 'package:apparule/src/core/ui/tabs.dart';
import 'package:material_ui/material_ui.dart';

/// AppFeedTabs — the Figma `Feed Tabs` row (483:2470): [AppTabs] in the feed
/// style with a value per tab, such as Following and For You.
class AppFeedTabs<T> extends StatelessWidget {
  const AppFeedTabs({
    required this.tabs,
    required this.selected,
    required this.onChanged,
    super.key,
  }) : assert(tabs.length > 1, 'feed tabs need 2+ tabs');

  /// Each tab's value mapped to its visible label, in order.
  final List<(T, String)> tabs;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => AppTabs(
    style: AppTabsStyle.feed,
    items: <AppTabItem>[for (final (_, label) in tabs) AppTabItem.text(label)],
    selected: tabs.indexWhere((tab) => tab.$1 == selected),
    onSelect: (i) => onChanged(tabs[i].$1),
  );
}
