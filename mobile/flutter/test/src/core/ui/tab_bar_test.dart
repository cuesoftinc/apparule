import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group('AppTabBar (${brightness.name} ${platform.name})', () {
        Future<void> pump(
          WidgetTester tester,
          AppTab active, {
          ValueChanged<AppTab>? onSelect,
        }) => pumpComponent(
          tester,
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              AppTabBar(
                active: active,
                onSelect: onSelect ?? (_) {},
              ),
            ],
          ),
          brightness: brightness,
          platform: platform,
          size: const Size(393, 852),
        );

        testWidgets('tapping a tab reports it', (tester) async {
          final selected = <AppTab>[];
          await pump(tester, AppTab.home, onSelect: selected.add);
          for (final tab in AppTab.values) {
            await tester.tap(find.bySemanticsLabel(tab.label(_en)));
          }
          expect(selected, AppTab.values);
        });

      });
    }
  }
}
