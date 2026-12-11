import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/duration_chip.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/story_tray.dart';
import 'package:apparule/src/core/ui/story_viewer_header.dart';
import 'package:apparule/src/core/ui/viewer_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      final tag = '${brightness.name} ${platform.name}';

      group('story and media parts ($tag)', () {
        Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
          tester,
          child,
          brightness: brightness,
          platform: platform,
        );

        testWidgets('StoryRing kinds draw and tap', (tester) async {
          var taps = 0;
          for (final kind in StoryRingKind.values) {
            await pump(
              tester,
              StoryRing(
                name: 'Sartoria Marchetti',
                image: null,
                kind: kind,
                onPressed: () => taps++,
              ),
            );
            expect(
              tester.getSize(find.byType(StoryRing)).width,
              StoryRingSize.l.box,
            );
            await tester.tap(find.byType(StoryRing));
          }
          expect(taps, StoryRingKind.values.length);
          await pump(
            tester,
            const StoryRing(
              name: 'Sartoria Marchetti',
              image: null,
              kind: StoryRingKind.live,
            ),
          );
          expect(find.byType(LiveBadge), findsOneWidget);
          await pump(
            tester,
            const StoryRing(
              name: 'Sartoria Marchetti',
              image: null,
              size: StoryRingSize.s,
            ),
          );
          expect(tester.getSize(find.byType(StoryRing)).width, 44);
        });

        testWidgets('StoryRing disabled ignores taps', (tester) async {
          await pump(
            tester,
            const StoryRing(name: 'Sartoria Marchetti', image: null),
          );
          await tester.tap(find.byType(StoryRing));
          expect(tester.takeException(), isNull);
        });

        testWidgets('StoryTray lists items and reports taps', (tester) async {
          final opened = <String>[];
          const items = <StoryTrayItem>[
            StoryTrayItem(
              id: 'a',
              name: 'Your Story',
              image: null,
              kind: StoryRingKind.ownAdd,
            ),
            StoryTrayItem(
              id: 'b',
              name: 'Sartoria Marchetti',
              image: null,
              kind: StoryRingKind.unseen,
            ),
            StoryTrayItem(
              id: 'c',
              name: 'Obiageli',
              image: null,
              kind: StoryRingKind.seen,
            ),
          ];
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: StoryTray(
                items: items,
                onOpen: (item) => opened.add(item.id),
              ),
            ),
          );
          expect(find.text('Sartoria Marchetti'), findsOneWidget);
          await tester.tap(find.byType(StoryRing).at(1));
          await tester.tap(find.byType(StoryRing).at(2));
          expect(opened, <String>['b', 'c']);
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: StoryTray(
                items: items,
                onOpen: (_) {},
                state: StoryTrayState.empty,
              ),
            ),
          );
          expect(find.byType(StoryRing), findsOneWidget);
        });

        testWidgets('StoryProgressBar fills earlier segments', (tester) async {
          await pump(
            tester,
            const SizedBox(
              width: 361,
              child: StoryProgressBar(count: 5, current: 2, progress: 0.5),
            ),
          );
          final fills = tester
              .widgetList<FractionallySizedBox>(
                find.byType(FractionallySizedBox),
              )
              .map((f) => f.widthFactor)
              .toList();
          expect(fills, <double?>[1, 1, 0.5, 0, 0]);
        });

        testWidgets('StoryViewerHeader routes menu and close', (tester) async {
          final calls = <String>[];
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: StoryViewerHeader(
                name: 'Sartoria Marchetti',
                image: null,
                age: '2h',
                onMenu: () => calls.add('menu'),
                onClose: () => calls.add('close'),
              ),
            ),
          );
          expect(find.text('2h'), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('More'));
          await tester.tap(find.bySemanticsLabel('Close'));
          expect(calls, <String>['menu', 'close']);
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: StoryViewerHeader(
                name: 'Sartoria Marchetti',
                image: null,
                age: '2h',
                onMenu: null,
                onClose: () {},
                sponsored: true,
              ),
            ),
          );
          expect(find.byType(SponsoredChip), findsOneWidget);
          expect(find.text('2h'), findsNothing);
        });

        testWidgets('the story reply composer sends the typed reply', (
          tester,
        ) async {
          final sent = <String>[];
          final controller = TextEditingController();
          addTearDown(controller.dispose);
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: AppComposer(
                variant: AppComposerVariant.onMedia,
                controller: controller,
                onSend: sent.add,
                hint: 'Send message',
              ),
            ),
          );
          await tester.enterText(find.byType(TextField), 'Love it');
          await tester.testTextInput.receiveAction(TextInputAction.send);
          expect(sent, <String>['Love it']);
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: AppComposer(
                variant: AppComposerVariant.onMedia,
                controller: controller,
                onSend: sent.add,
                hint: 'Send message',
                state: AppComposerState.sent,
                sentLabel: 'Sent',
              ),
            ),
          );
          expect(find.text('Sent'), findsOneWidget);
        });

        testWidgets('QuickReactions reports the tapped emoji', (tester) async {
          final reacted = <String>[];
          await pump(
            tester,
            SizedBox(width: 361, child: QuickReactions(onReact: reacted.add)),
          );
          await tester.tap(find.text('🔥'));
          expect(reacted, <String>['🔥']);
        });

        testWidgets('LookTagChip look and follow', (tester) async {
          var taps = 0;
          await pump(
            tester,
            LookTagChip(
              label: 'Teal Kaftan · ₦120,000',
              onPressed: () => taps++,
            ),
          );
          await tester.tap(find.byType(LookTagChip));
          expect(taps, 1);
          expect(find.text('Teal Kaftan · ₦120,000'), findsOneWidget);
          await pump(
            tester,
            LookTagChip(
              label: 'Follow',
              kind: LookTagKind.follow,
              onPressed: () => taps++,
            ),
          );
          expect(tester.getSize(find.byType(LookTagChip)).height, 48);
        });

        testWidgets('ViewerRow shows the heart and Replied tag', (
          tester,
        ) async {
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: ViewerRow(
                name: 'Obiageli Nnamdi',
                image: null,
                seenAgo: '12m',
                reaction: '🔥',
                replied: true,
                onPressed: () {},
              ),
            ),
          );
          expect(find.text('Replied'), findsOneWidget);
          expect(find.byIcon(AppIcons.heart), findsOneWidget);
          expect(find.text('12m'), findsOneWidget);
        });

        testWidgets('LiveBadge, SponsoredChip, DurationChip labels', (
          tester,
        ) async {
          await pump(
            tester,
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                LiveBadge(),
                LiveBadge(kind: LiveBadgeKind.replay),
                SponsoredChip(),
                DurationChip(duration: Duration(seconds: 84)),
              ],
            ),
          );
          expect(find.text('LIVE'), findsOneWidget);
          expect(find.text('Replay'), findsOneWidget);
          expect(find.text('Sponsored'), findsOneWidget);
          expect(find.text('1:24'), findsOneWidget);
        });

        testWidgets('SoundToggle swaps the glyph and taps', (tester) async {
          var taps = 0;
          await pump(tester, SoundToggle(muted: true, onPressed: () => taps++));
          expect(find.bySemanticsLabel('Sound off'), findsOneWidget);
          await tester.tap(find.byType(SoundToggle));
          expect(taps, 1);
          await pump(
            tester,
            SoundToggle(muted: false, onPressed: () => taps++),
          );
          expect(find.bySemanticsLabel('Sound on'), findsOneWidget);
        });

        testWidgets('MediaAction layouts, counts and activation', (
          tester,
        ) async {
          final handle = tester.ensureSemantics();
          var taps = 0;
          for (final kind in MediaActionKind.values) {
            for (final layout in MediaActionLayout.values) {
              await pump(
                tester,
                MediaAction(
                  kind: kind,
                  layout: layout,
                  count: '4.7k',
                  onPressed: () => taps++,
                  semanticLabel: kind.name,
                ),
              );
              expect(find.text('4.7k'), findsOneWidget);
              expect(
                tester.getSize(find.byType(MediaAction)).height,
                greaterThanOrEqualTo(44),
              );
              await tester.tap(find.byType(MediaAction));
            }
          }
          expect(taps, MediaActionKind.values.length * 2);
          await pump(
            tester,
            MediaAction(
              kind: MediaActionKind.repost,
              active: true,
              onPressed: () {},
              semanticLabel: 'Repost',
            ),
          );
          expect(
            tester.getSemantics(find.byType(MediaAction)),
            matchesSemantics(
              label: 'Repost',
              isButton: true,
              isEnabled: true,
              isSelected: true,
              hasEnabledState: true,
              hasSelectedState: true,
              hasTapAction: true,
              isFocusable: true,
            ),
          );
          handle.dispose();
        });

        testWidgets('MediaOverlay fills and ignores pointers', (tester) async {
          await pump(
            tester,
            SizedBox(
              width: 100,
              height: 100,
              child: Stack(
                children: <Widget>[
                  for (final kind in MediaOverlayKind.values)
                    Positioned.fill(child: MediaOverlay(kind: kind)),
                ],
              ),
            ),
          );
          expect(find.byType(MediaOverlay), findsNWidgets(4));
        });
      });
    }
  }
}
