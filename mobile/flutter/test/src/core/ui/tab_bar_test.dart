import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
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
          bool onMedia = false,
        }) => pumpComponent(
          tester,
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              AppTabBar(
                active: active,
                onSelect: onSelect ?? (_) {},
                onMedia: onMedia,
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

        testWidgets('one floating bar on both platforms, sized by the tokens', (
          tester,
        ) async {
          await pump(tester, AppTab.home);
          final ios = platform == TargetPlatform.iOS;
          expect(find.byType(FloatingGlass), findsOneWidget);
          final pill = find.byType(FloatingGlass);
          final android =
              2 * AppLayoutTokens.barInset +
              AppLayoutTokens.barItemWidth * AppTab.values.length;
          // iOS spans the window less 22 each side (Instagram iOS, 358 on 402).
          final expected = ios
              ? 393 - 2 * AppLayoutTokens.barMarginIos
              : android;
          expect(tester.getSize(pill).width, expected);
          expect(tester.getSize(pill).height, AppLayoutTokens.barHeight);
          if (ios) {
            expect(find.byType(BackdropFilter), findsOneWidget);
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
        });

        testWidgets('sits at the floating bar rest offset, centred', (
          tester,
        ) async {
          await pump(tester, AppTab.home);
          final context = tester.element(find.byType(AppTabBar));
          final rect = tester.getRect(find.byType(FloatingGlass));
          expect(
            852 - rect.bottom,
            floatingBarRestOffset(context),
          );
          expect(rect.center.dx, closeTo(393 / 2, 0.5));
        });

        testWidgets('every tab is at least a 48 touch target', (tester) async {
          await pump(tester, AppTab.home);
          for (final tab in AppTab.values) {
            final size = tester.getSize(find.bySemanticsLabel(tab.label(_en)));
            expect(size.width, greaterThanOrEqualTo(48), reason: tab.name);
            expect(size.height, greaterThanOrEqualTo(48), reason: tab.name);
          }
        });

        testWidgets('over media draws the media variant of the glass', (
          tester,
        ) async {
          await pump(tester, AppTab.reels, onMedia: true);
          final glass = tester.widget<FloatingGlass>(
            find.byType(FloatingGlass),
          );
          expect(glass.media, isTrue);
          final colors = colorsOf(brightness);
          final ios = platform == TargetPlatform.iOS;
          expect(
            fillOf(ios ? colors.mediaPill : colors.bgImmersive),
            findsWidgets,
          );
          await pump(tester, AppTab.home);
          expect(
            tester.widget<FloatingGlass>(find.byType(FloatingGlass)).media,
            isFalse,
          );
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
