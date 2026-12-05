import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/platform_golden.dart';

/// Tab Bar (Figma 17:269): Active x5 on iOS (floating glass pill) and
/// Android (flat docked bar), with and without the Messages unread dot,
/// Light and Dark.
void main() {
  platformGoldenTest(
    'AppTabBar matrix',
    fileName: 'tab_bar',
    columns: 2,
    scenarios: <String, Widget Function()>{
      for (final tab in AppTab.values)
        'active ${tab.name}': () => AppTabBar(
          active: tab,
          messagesUnread: tab != AppTab.messages,
          onSelect: (_) {},
        ),
    },
  );
}
