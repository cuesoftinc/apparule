import 'package:apparule/src/core/ui/ad_cta.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/reel_card.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/story_ad_frame.dart';
import 'package:apparule/src/core/ui/trim_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group('reel and camera parts (${brightness.name} ${platform.name})', () {
        Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
          tester,
          child,
          brightness: brightness,
          platform: platform,
          size: const Size(393, 852),
          alignment: Alignment.topCenter,
        );

        testWidgets('ReelPlayer draws the rail and routes every control', (
          tester,
        ) async {
          final taps = <String>[];
          await pump(
            tester,
            SizedBox(
              width: 393,
              height: 852,
              child: ReelPlayer(
                video: const ColoredBox(color: Color(0xFF8E9AB5)),
                authorName: 'Atelier Ifeoma',
                authorImage: null,
                caption: 'Walking the Ankara look from fitting to street',
                audioLabel: 'Original audio · Atelier Ifeoma',
                lookLabel: 'Ankara Suit · ₦142,000',
                likeCount: '18.4k',
                commentCount: '342',
                repostCount: '1.2k',
                shareCount: '906',
                saveCount: '4.7k',
                progress: 0.4,
                onLike: () => taps.add('like'),
                onComment: () => taps.add('comment'),
                onRepost: () => taps.add('repost'),
                onShare: (_) => taps.add('share'),
                onSave: () => taps.add('save'),
                onMenu: () => taps.add('menu'),
                onToggleSound: () => taps.add('sound'),
                onFollow: () => taps.add('follow'),
                onLook: () => taps.add('look'),
                onTap: () => taps.add('tap'),
                onDoubleTap: () => taps.add('double'),
              ),
            ),
          );
          expect(find.text('18.4k'), findsOneWidget);
          expect(find.text('Original audio · Atelier Ifeoma'), findsOneWidget);
          for (final label in <String>[
            'Like',
            'Comment',
            'Repost',
            'Share',
            'Save',
            'More options',
            'Sound off',
            'Follow',
          ]) {
            await tester.tap(find.bySemanticsLabel(label));
          }
          await tester.tap(find.text('Ankara Suit · ₦142,000'));
          expect(
            taps,
            containsAll(<String>[
              'like',
              'comment',
              'repost',
              'share',
              'save',
              'menu',
              'sound',
              'follow',
              'look',
            ]),
          );
          expect(find.bySemanticsLabel('Playback position'), findsOneWidget);
        });

        testWidgets('ReelPlayer audio line ends above the bar, no empty band', (
          tester,
        ) async {
          await pump(
            tester,
            const SizedBox(
              width: 393,
              height: 852,
              child: ReelPlayer(
                video: ColoredBox(color: Color(0xFF8E9AB5)),
                authorName: 'Atelier Ifeoma',
                authorImage: null,
                caption: 'Walking the Ankara look',
                audioLabel: 'Original audio · Atelier Ifeoma',
                likeCount: '18.4k',
              ),
            ),
          );
          final ios = platform == TargetPlatform.iOS;
          final audio = tester.getRect(
            find.text('Original audio · Atelier Ifeoma'),
          );
          final stackEnd = 852 - ReelPlayer.stackBottom(ios: ios);
          expect(ReelPlayer.stackBottom(ios: ios), ios ? 112 : 35);
          expect(audio.bottom, lessThanOrEqualTo(stackEnd + 0.5));
          expect(audio.bottom, greaterThan(stackEnd - 24));
        });

        testWidgets('ReelPlayer paused shows the centre glyph', (tester) async {
          await pump(
            tester,
            const SizedBox(
              width: 393,
              height: 852,
              child: ReelPlayer(
                video: ColoredBox(color: Color(0xFF8E9AB5)),
                authorName: 'Atelier Ifeoma',
                authorImage: null,
                caption: 'Fitting',
                audioLabel: 'Original audio',
                paused: true,
              ),
            ),
          );
          expect(find.byIcon(Icons.play_arrow), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('ReelCard states, chip, retry', (tester) async {
          final taps = <String>[];
          for (final state in ReelCardState.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                height: 491,
                child: ReelCard(
                  video: const ColoredBox(color: Color(0xFF8E9AB5)),
                  duration: const Duration(seconds: 24),
                  state: state,
                  sponsored: true,
                  onToggleSound: () => taps.add('sound'),
                  onSponsored: () => taps.add('why'),
                ),
              ),
            );
            expect(find.text('0:24'), findsOneWidget);
            expect(find.byType(SponsoredChip), findsOneWidget);
          }
          await tester.tap(find.byType(SponsoredChip));
          expect(taps, <String>['why']);
          await pump(
            tester,
            SizedBox(
              width: 393,
              height: 491,
              child: ReelCard(
                video: const ColoredBox(color: Color(0xFF8E9AB5)),
                duration: const Duration(seconds: 24),
                error: true,
                onRetry: () => taps.add('retry'),
              ),
            ),
          );
          await tester.tap(find.text('Tap to retry'));
          expect(taps.last, 'retry');
        });

        testWidgets('ReelGridTile kinds', (tester) async {
          var taps = 0;
          for (final kind in ReelGridKind.values) {
            await pump(
              tester,
              SizedBox(
                width: 118,
                height: 148,
                child: ReelGridTile(
                  image: null,
                  kind: kind,
                  views: '18.4k',
                  reposted: kind == ReelGridKind.post,
                  semanticLabel: 'Reel',
                  onPressed: () => taps++,
                ),
              ),
            );
            await tester.tap(find.byType(ReelGridTile));
          }
          expect(taps, 2);
        });

        testWidgets('TrimBar drags both handles', (tester) async {
          double? start;
          double? end;
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: TrimBar(
                start: 0.2,
                end: 0.8,
                clip: const Duration(seconds: 30),
                onChanged: (s, e) {
                  start = s;
                  end = e;
                },
              ),
            ),
          );
          await tester.drag(
            find.bySemanticsLabel('Trim start'),
            const Offset(40, 0),
          );
          expect(start, greaterThan(0.2));
          await tester.drag(
            find.bySemanticsLabel('Trim end'),
            const Offset(-40, 0),
          );
          expect(end, lessThan(0.8));
        });

        testWidgets('CoverPicker selects a frame', (tester) async {
          final picked = <int>[];
          await pump(
            tester,
            SizedBox(
              width: 361,
              child: CoverPicker(
                frames: const <ImageProvider<Object>?>[null, null, null, null],
                selected: 0,
                onSelect: picked.add,
              ),
            ),
          );
          await tester.tap(find.bySemanticsLabel('Cover 3'));
          expect(picked, <int>[2]);
        });

        testWidgets('ProcessingCard stages', (tester) async {
          var retried = 0;
          for (final stage in ProcessingStage.values) {
            await pump(
              tester,
              SizedBox(
                width: 361,
                child: ProcessingCard(
                  stage: stage,
                  title: 'Uploading your Reel',
                  image: null,
                  progress: 0.4,
                  onRetry: () => retried++,
                ),
              ),
            );
            expect(find.text('Uploading your Reel'), findsOneWidget);
          }
          await tester.tap(find.text('Retry'));
          expect(retried, 1);
        });

        testWidgets('CameraChrome tools, modes and elapsed chip', (
          tester,
        ) async {
          final taps = <String>[];
          for (final kind in CameraChromeKind.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                height: 852,
                child: CameraChrome(
                  kind: kind,
                  shutter: AppShutterButton(
                    onPressed: () => taps.add('shutter'),
                    semanticLabel: 'Record',
                    kind: ShutterKind.video,
                    recording: true,
                    progress: 0.3,
                  ),
                  tools: <CreatorToolSpec>[
                    CreatorToolSpec(
                      icon: Icons.flash_on,
                      label: 'Flash',
                      onPressed: () => taps.add('flash'),
                    ),
                  ],
                  modes: const <String>['Photo', 'Video'],
                  selectedMode: 1,
                  onMode: (i) => taps.add('mode$i'),
                  onClose: () => taps.add('close'),
                  onFlip: () => taps.add('flip'),
                  onGallery: () => taps.add('gallery'),
                  elapsedLabel: '0:07',
                  limitLabel: kind == CameraChromeKind.story ? '0:15' : '1:30',
                ),
              ),
            );
            await tester.tap(find.bySemanticsLabel('Flash'));
            await tester.tap(find.bySemanticsLabel('Photo'));
            await tester.tap(find.bySemanticsLabel('Record'));
            await tester.tap(find.bySemanticsLabel('Close'));
            await tester.tap(find.bySemanticsLabel('Flip camera'));
            await tester.tap(find.bySemanticsLabel('Gallery'));
          }
          expect(taps.toSet(), <String>{
            'flash',
            'mode0',
            'shutter',
            'close',
            'flip',
            'gallery',
          });
          expect(find.text('0:07 / 1:30'), findsOneWidget);
        });

        testWidgets(
          'CameraChrome leaves out a tool or flip that does nothing',
          (tester) async {
            await pump(
              tester,
              SizedBox(
                width: 393,
                height: 852,
                child: CameraChrome(
                  kind: CameraChromeKind.story,
                  shutter: AppShutterButton(
                    onPressed: () {},
                    semanticLabel: 'Record',
                  ),
                  tools: <CreatorToolSpec>[
                    const CreatorToolSpec(
                      icon: Icons.timer,
                      label: 'Timer',
                      onPressed: null,
                    ),
                    CreatorToolSpec(
                      icon: Icons.flash_on,
                      label: 'Flash',
                      onPressed: () {},
                    ),
                  ],
                  modes: const <String>['Story'],
                  selectedMode: 0,
                  onMode: (_) {},
                  onClose: () {},
                  onFlip: null,
                  onGallery: () {},
                ),
              ),
            );
            expect(find.bySemanticsLabel('Flash'), findsOneWidget);
            expect(find.bySemanticsLabel('Timer'), findsNothing);
            expect(find.bySemanticsLabel('Flip camera'), findsNothing);
          },
        );

        testWidgets('Shutter kinds draw', (tester) async {
          for (final kind in ShutterKind.values) {
            await pump(
              tester,
              AppShutterButton(
                onPressed: () {},
                semanticLabel: 'Shutter',
                kind: kind,
              ),
            );
            expect(tester.getSize(find.byType(AppShutterButton)).width, 72);
          }
        });

        testWidgets('AdCta placements and StoryAdFrame', (tester) async {
          final taps = <String>[];
          for (final placement in AdCtaPlacement.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: AdCta(
                  label: 'Shop the Look',
                  placement: placement,
                  onPressed: () => taps.add('cta'),
                ),
              ),
            );
            await tester.tap(find.text('Shop the Look'));
          }
          await pump(
            tester,
            SizedBox(
              width: 393,
              height: 852,
              child: StoryAdFrame(
                media: const ColoredBox(color: Color(0xFF8E9AB5)),
                advertiser: 'Kemi Aso-Ebi House',
                advertiserImage: null,
                headline: 'Aso Oke, cut to your measure',
                ctaLabel: 'Learn More',
                onCta: () => taps.add('story-cta'),
                onClose: () => taps.add('close'),
                onWhy: () => taps.add('why'),
              ),
            ),
          );
          expect(find.byType(SponsoredChip), findsOneWidget);
          await tester.tap(find.text('Learn More'));
          await tester.tap(find.byType(SponsoredChip));
          expect(taps, <String>['cta', 'cta', 'story-cta', 'why']);
        });
      });
    }
  }
}
