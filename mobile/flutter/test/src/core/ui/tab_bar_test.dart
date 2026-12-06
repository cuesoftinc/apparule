import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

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
          bool unread = false,
          ValueChanged<AppTab>? onSelect,
        }) => pumpComponent(
          tester,
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              AppTabBar(
                active: active,
                messagesUnread: unread,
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
              expect(find.bySemanticsLabel(tab.label), findsNothing);
            }
          }
        });

        testWidgets('has the five tabs in the Figma order', (tester) async {
          expect(AppTab.values.map((t) => t.label), <String>[
            'Home',
            'Reels',
            'Messages',
            'Discover',
            'You',
          ]);
          await pump(tester, AppTab.home);
          for (final tab in AppTab.values) {
            expect(find.bySemanticsLabel(tab.label), findsOneWidget);
          }
        });

        testWidgets('tapping a tab reports it', (tester) async {
          final selected = <AppTab>[];
          await pump(tester, AppTab.home, onSelect: selected.add);
          for (final tab in AppTab.values) {
            await tester.tap(find.bySemanticsLabel(tab.label));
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

        testWidgets('the unread dot rides the Messages tab only', (
          tester,
        ) async {
          await pump(tester, AppTab.home, unread: true);
          expect(
            tester.getSemantics(find.bySemanticsLabel('Messages')).value,
            'unread',
          );
          expect(
            tester.getSemantics(find.bySemanticsLabel('Home')).value,
            isEmpty,
          );
        });

        testWidgets('iOS is a floating pill and Android a flat docked bar', (
          tester,
        ) async {
          await pump(tester, AppTab.home);
          final size = tester.getSize(find.byType(AppTabBar));
          if (platform == TargetPlatform.iOS) {
            // The 58 pill 19 above the bottom edge, no fade under it.
            expect(size.height, 58 + 19);
            expect(tester.getSize(find.byType(BackdropFilter)).width, 358);
            expect(
              find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).gradient != null,
              ),
              findsNothing,
            );
          } else {
            expect(size.height, 64);
            expect(find.byType(BackdropFilter), findsNothing);
          }
        });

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
