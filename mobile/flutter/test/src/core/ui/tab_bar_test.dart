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

        testWidgets('draws nothing beside the side rail (iPad widths)', (
          tester,
        ) async {
          for (final size in const <Size>[
            Size(744, 1133),
            Size(834, 1194),
            Size(1133, 744),
          ]) {
            await pumpComponent(
              tester,
              AppTabBar(active: AppTab.home, onSelect: (_) {}),
              brightness: brightness,
              platform: platform,
              size: size,
            );
            for (final tab in AppTab.values) {
              expect(find.bySemanticsLabel(tab.label(_en)), findsNothing);
            }
          }
        });

        testWidgets('has the five tabs in the Figma order', (tester) async {
          expect(AppTab.values.map((t) => t.label(_en)), <String>[
            'Home',
            'Discover',
            'Measure',
            'Reels',
            'You',
          ]);
          await pump(tester, AppTab.home);
          for (final tab in AppTab.values) {
            expect(find.bySemanticsLabel(tab.label(_en)), findsOneWidget);
          }
        });

        testWidgets('tapping a tab reports it', (tester) async {
          final selected = <AppTab>[];
          await pump(tester, AppTab.home, onSelect: selected.add);
          for (final tab in AppTab.values) {
            await tester.tap(find.bySemanticsLabel(tab.label(_en)));
          }
          expect(selected, AppTab.values);
        });

        testWidgets('the active tab sits in an accent tint capsule', (
          tester,
        ) async {
          await pump(tester, AppTab.reels);
          final tint = colorsOf(brightness).accentTint;
          expect(fillOf(tint), findsOneWidget);
          await pump(tester, AppTab.you);
          expect(fillOf(tint), findsOneWidget);
        });

        testWidgets('Measure sits in the centre of the bar', (tester) async {
          await pump(tester, AppTab.home);
          final centre = tester.getCenter(find.bySemanticsLabel('Measure'));
          expect(centre.dx, closeTo(393 / 2, 0.5));
        });

        testWidgets(
          'both platforms draw the 58 pill 19 above the bottom edge',
          (tester) async {
            await pump(tester, AppTab.home);
            final size = tester.getSize(find.byType(AppTabBar));
            expect(size.height, 58 + 19);
            final ios = platform == TargetPlatform.iOS;
            if (ios) {
              expect(tester.getSize(find.byType(BackdropFilter)).width, 358);
            } else {
              // Solid, no blur: the shadow is the only softness under it.
              expect(find.byType(BackdropFilter), findsNothing);
              expect(fillOf(colorsOf(brightness).bgSurface), findsWidgets);
            }
            expect(
              find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).gradient != null,
              ),
              findsNothing,
            );
          },
        );

        testWidgets('the platform override wins over the theme', (
          tester,
        ) async {
          await pumpComponent(
            tester,
            AppTabBar(
              active: AppTab.home,
              onSelect: (_) {},
              platform: platform == TargetPlatform.iOS
                  ? AppPlatform.android
                  : AppPlatform.ios,
            ),
            brightness: brightness,
            platform: platform,
          );
          expect(
            find.byType(BackdropFilter),
            platform == TargetPlatform.iOS ? findsNothing : findsOneWidget,
          );
        });
      });
    }
  }
}
