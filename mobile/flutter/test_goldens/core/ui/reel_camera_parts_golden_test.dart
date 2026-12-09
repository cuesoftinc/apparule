import 'package:apparule/src/core/ui/ad_cta.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/reel_card.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/story_ad_frame.dart';
import 'package:apparule/src/core/ui/trim_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

const _media = ColoredBox(color: Color(0xFF5A6478));

Widget _player({bool paused = false, bool liked = false}) => SizedBox(
  height: 852,
  child: ReelPlayer(
    video: _media,
    authorName: 'Atelier Ifeoma',
    authorImage: null,
    caption:
        'Walking the Ankara look from fitting to street, all cut to measure',
    audioLabel: 'Original audio · Atelier Ifeoma',
    lookLabel: 'Ankara Suit · ₦142,000',
    likeCount: '18.4k',
    commentCount: '342',
    repostCount: '1.2k',
    shareCount: '906',
    saveCount: '4.7k',
    paused: paused,
    liked: liked,
    progress: 0.4,
    onLike: () {},
    onComment: () {},
    onRepost: () {},
    onShare: (_) {},
    onSave: () {},
    onMenu: () {},
    onToggleSound: () {},
    onFollow: () {},
    onLook: () {},
  ),
);

/// Reel Player (277:2242), Reel Card (277:2135), Reel Grid Tile (277:1143),
/// Trim Bar, Cover Picker, Processing Card (277:1232), Camera Chrome
/// (277:2285), Shutter (18:155), Ad CTA (277:1043), Story Ad Frame
/// (285:2637). Light and Dark, iOS and Android.
void main() {
  platformGoldenTest(
    'Reel Player playing, paused, liked',
    fileName: 'reel_player',
    scenarios: <String, Widget Function()>{
      'playing': _player,
      'paused': () => _player(paused: true),
      'liked': () => _player(liked: true),
    },
  );

  platformGoldenTest(
    'Reel Card and grid tiles',
    fileName: 'reel_card',
    pumpBeforeTest: pumpFrame,
    scenarios: <String, Widget Function()>{
      for (final state in ReelCardState.values)
        'card ${state.name}': () => SizedBox(
          height: 491,
          child: ReelCard(
            video: _media,
            duration: const Duration(seconds: 24),
            state: state,
            onToggleSound: () {},
          ),
        ),
      'card sponsored': () => SizedBox(
        height: 491,
        child: ReelCard(
          video: _media,
          duration: const Duration(seconds: 24),
          sponsored: true,
          onSponsored: () {},
          onToggleSound: () {},
        ),
      ),
      'card error': () => const SizedBox(
        height: 491,
        child: ReelCard(
          video: _media,
          duration: Duration(seconds: 24),
          error: true,
        ),
      ),
      'grid tiles': () => Row(
        children: <Widget>[
          Expanded(
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: ReelGridTile(
                image: null,
                views: '18.4k',
                semanticLabel: 'Reel',
                onPressed: () {},
              ),
            ),
          ),
          Expanded(
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: ReelGridTile(
                image: null,
                kind: ReelGridKind.post,
                reposted: true,
                semanticLabel: 'Post',
                onPressed: () {},
              ),
            ),
          ),
        ],
      ),
    },
  );

  platformGoldenTest(
    'Trim, cover and processing',
    fileName: 'reel_creator_parts',
    width: 361,
    scenarios: <String, Widget Function()>{
      'trim': () => TrimBar(
        start: 0.15,
        end: 0.8,
        clip: const Duration(seconds: 30),
        onChanged: (_, _) {},
      ),
      // The picker lays its grid out from its width and has no intrinsic
      // height, so the table cell is a fixed box.
      'cover': () => SizedBox(
        width: 361,
        height: 120,
        child: CoverPicker(
          frames: const <ImageProvider<Object>?>[null, null, null, null],
          selected: 1,
          onSelect: (_) {},
        ),
      ),
      for (final stage in ProcessingStage.values)
        'processing ${stage.name}': () => ProcessingCard(
          stage: stage,
          title: stage == ProcessingStage.failed
              ? 'Could not upload your Reel'
              : 'Uploading your Reel',
          detail: 'Keep the app open',
          image: null,
          progress: 0.45,
          onRetry: () {},
        ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Camera Chrome and Shutter',
    fileName: 'camera_chrome',
    scenarios: <String, Widget Function()>{
      for (final kind in CameraChromeKind.values)
        'camera ${kind.name}': () => SizedBox(
          height: 852,
          child: ColoredBox(
            color: const Color(0xFF3A4358),
            child: CameraChrome(
              kind: kind,
              shutter: AppShutterButton(
                onPressed: () {},
                semanticLabel: 'Record',
                kind: ShutterKind.video,
                recording: kind == CameraChromeKind.reel,
                progress: 0.3,
              ),
              tools: <CreatorToolSpec>[
                CreatorToolSpec(
                  icon: Icons.flash_on,
                  label: 'Flash',
                  onPressed: () {},
                ),
                CreatorToolSpec(
                  icon: Icons.timer,
                  label: 'Timer',
                  onPressed: () {},
                  active: true,
                ),
              ],
              modes: kind == CameraChromeKind.story
                  ? const <String>['Photo', 'Video']
                  : const <String>['Reel'],
              selectedMode: kind == CameraChromeKind.story ? 0 : 0,
              onMode: (_) {},
              onClose: () {},
              onFlip: () {},
              onGallery: () {},
              elapsedLabel: kind == CameraChromeKind.reel ? '0:07' : null,
              limitLabel: '1:30',
            ),
          ),
        ),
      'shutters': () => ColoredBox(
        color: const Color(0xFF3A4358),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: <Widget>[
            AppShutterButton(onPressed: () {}, semanticLabel: 'Photo'),
            AppShutterButton(
              onPressed: () {},
              semanticLabel: 'Video',
              kind: ShutterKind.video,
            ),
            AppShutterButton(
              onPressed: () {},
              semanticLabel: 'Recording',
              kind: ShutterKind.video,
              recording: true,
              progress: 0.5,
            ),
            const AppShutterButton(onPressed: null, semanticLabel: 'Off'),
          ],
        ),
      ),
    },
  );

  platformGoldenTest(
    'Ad CTA and Story Ad Frame',
    fileName: 'ad_story',
    scenarios: <String, Widget Function()>{
      'cta feed': () => AdCta(label: 'Shop the Look', onPressed: () {}),
      'cta story': () => const GoldenMediaBackdrop(
        child: Align(
          alignment: Alignment.centerLeft,
          child: AdCta(
            label: 'Learn More',
            onPressed: null,
            placement: AdCtaPlacement.story,
          ),
        ),
      ),
      'story ad': () => SizedBox(
        height: 852,
        child: StoryAdFrame(
          media: _media,
          advertiser: 'Kemi Aso-Ebi House',
          advertiserImage: null,
          headline: 'Aso Oke, cut to your measure',
          ctaLabel: 'Learn More',
          onCta: () {},
          onClose: () {},
          onWhy: () {},
          onMenu: () {},
          current: 2,
          progress: 0.5,
        ),
      ),
    },
  );
}
