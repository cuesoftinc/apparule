import 'package:apparule/src/core/ui/app_composer.dart';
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
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

/// Story and media parts: Story Ring (276:910), Story Tray (276:975),
/// Story Progress Bar, Story Viewer Header, Story Reply Bar, Viewer Row,
/// Look Tag Chip, Quick Reactions, Sponsored Chip, Live Badge, Duration
/// Chip, Sound Toggle, Media Action (465:5079), Overlay. Light and Dark on
/// iOS and Android; image-free so the PNGs are deterministic.
void main() {
  platformGoldenTest(
    'Story Ring kinds and sizes',
    fileName: 'story_ring',
    columns: 3,
    width: 100,
    scenarios: <String, Widget Function()>{
      for (final kind in StoryRingKind.values)
        'L ${kind.name}': () => Center(
          child: StoryRing(name: 'Sartoria Marchetti', image: null, kind: kind),
        ),
      'S unseen': () => const Center(
        child: StoryRing(
          name: 'Sartoria Marchetti',
          image: null,
          size: StoryRingSize.s,
        ),
      ),
      'L loading': () => const Center(
        child: StoryRing(
          name: 'Sartoria Marchetti',
          image: null,
          loading: true,
        ),
      ),
      'L disabled': () => const Center(
        child: StoryRing(name: 'Sartoria Marchetti', image: null),
      ),
    },
  );

  platformGoldenTest(
    'Story Tray states',
    fileName: 'story_tray',
    scenarios: <String, Widget Function()>{
      for (final state in StoryTrayState.values)
        state.name: () => StoryTray(
          state: state,
          onOpen: (_) {},
          items: const <StoryTrayItem>[
            StoryTrayItem(
              id: 'live',
              name: 'Kemi Aso-Ebi House',
              image: null,
              kind: StoryRingKind.live,
            ),
            StoryTrayItem(
              id: 'own',
              name: 'Your Story',
              image: null,
              kind: StoryRingKind.ownAdd,
            ),
            StoryTrayItem(
              id: 'kola',
              name: 'Sartoria Marchetti',
              image: null,
              kind: StoryRingKind.unseen,
            ),
            StoryTrayItem(
              id: 'nneka',
              name: 'Obiageli',
              image: null,
              kind: StoryRingKind.seen,
            ),
          ],
        ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Story viewer chrome',
    fileName: 'story_viewer_chrome',
    width: 361,
    scenarios: <String, Widget Function()>{
      'progress': () => const GoldenMediaBackdrop(
        child: StoryProgressBar(count: 5, current: 2, progress: 0.5),
      ),
      'header': () => GoldenMediaBackdrop(
        child: StoryViewerHeader(
          name: 'Sartoria Marchetti',
          image: null,
          age: '2h',
          onMenu: () {},
          onClose: () {},
        ),
      ),
      'header sponsored': () => GoldenMediaBackdrop(
        child: StoryViewerHeader(
          name: 'Kemi Aso-Ebi House',
          image: null,
          age: '',
          sponsored: true,
          onMenu: () {},
          onClose: () {},
        ),
      ),
      'reply default': () => GoldenMediaBackdrop(
        child: AppComposer(
          variant: AppComposerVariant.onMedia,
          controller: TextEditingController(),
          onSend: (_) {},
          hint: 'Send message',
        ),
      ),
      'reply sent': () => GoldenMediaBackdrop(
        child: AppComposer(
          variant: AppComposerVariant.onMedia,
          controller: TextEditingController(),
          onSend: (_) {},
          hint: 'Send message',
          state: AppComposerState.sent,
          sentLabel: 'Sent',
        ),
      ),
      'quick reactions': () =>
          GoldenMediaBackdrop(child: QuickReactions(onReact: (_) {})),
      'look tag': () => GoldenMediaBackdrop(
        child: LookTagChip(label: 'Teal Kaftan · ₦120,000', onPressed: () {}),
      ),
      'follow tag': () => GoldenMediaBackdrop(
        child: LookTagChip(
          label: 'Follow',
          kind: LookTagKind.follow,
          onPressed: () {},
        ),
      ),
      'look tag disabled': () => const GoldenMediaBackdrop(
        child: LookTagChip(label: 'Teal Kaftan · ₦120,000', onPressed: null),
      ),
    },
  );

  platformGoldenTest(
    'Viewer row and chips',
    fileName: 'viewer_row_and_chips',
    width: 361,
    scenarios: <String, Widget Function()>{
      'viewer row': () => ViewerRow(
        name: 'Obiageli Nnamdi',
        image: null,
        seenAgo: '12m',
        reaction: '🔥',
        replied: true,
        onPressed: () {},
      ),
      'viewer row plain': () => ViewerRow(
        name: 'Chinedu Okeke',
        image: null,
        seenAgo: '1h',
        onPressed: () {},
      ),
      'live badges': () => const Row(
        children: <Widget>[
          LiveBadge(),
          SizedBox(width: 8),
          LiveBadge(kind: LiveBadgeKind.replay),
        ],
      ),
      'sponsored + duration': () => const Row(
        children: <Widget>[
          SponsoredChip(),
          SizedBox(width: 8),
          GoldenMediaBackdrop(
            width: 220,
            child: Row(
              children: <Widget>[
                SponsoredChip(),
                SizedBox(width: 8),
                DurationChip(duration: Duration(seconds: 84)),
              ],
            ),
          ),
        ],
      ),
    },
  );

  platformGoldenTest(
    'Media Action and Sound Toggle',
    fileName: 'media_action',
    width: 361,
    scenarios: <String, Widget Function()>{
      'inline': () => Row(
        children: <Widget>[
          for (final kind in MediaActionKind.values.take(5))
            MediaAction(
              kind: kind,
              count: kind == MediaActionKind.save ? null : '4.7k',
              onPressed: () {},
              semanticLabel: kind.name,
            ),
        ],
      ),
      'inline active': () => Row(
        children: <Widget>[
          MediaAction(
            kind: MediaActionKind.like,
            active: true,
            count: '4.7k',
            onPressed: () {},
            semanticLabel: 'Like',
          ),
          MediaAction(
            kind: MediaActionKind.repost,
            active: true,
            count: '142',
            onPressed: () {},
            semanticLabel: 'Repost',
          ),
          MediaAction(
            kind: MediaActionKind.save,
            active: true,
            onPressed: () {},
            semanticLabel: 'Save',
          ),
        ],
      ),
      'rail': () => GoldenMediaBackdrop(
        width: 80,
        child: Column(
          children: <Widget>[
            for (final kind in MediaActionKind.values.take(5))
              MediaAction(
                kind: kind,
                layout: MediaActionLayout.rail,
                count: '18.4k',
                onPressed: () {},
                semanticLabel: kind.name,
              ),
          ],
        ),
      ),
      'disabled': () => const MediaAction(
        kind: MediaActionKind.comment,
        count: '86',
        onPressed: null,
        semanticLabel: 'Comment',
      ),
      'sound toggle': () => GoldenMediaBackdrop(
        width: 120,
        child: Row(
          children: <Widget>[
            SoundToggle(muted: false, onPressed: () {}),
            SoundToggle(muted: true, onPressed: () {}),
            const SoundToggle(muted: true, onPressed: null),
          ],
        ),
      ),
      'overlays': () => SizedBox(
        height: 120,
        child: Row(
          children: <Widget>[
            for (final kind in MediaOverlayKind.values)
              Expanded(
                child: Stack(
                  children: <Widget>[
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xFF8E9AB5)),
                    ),
                    Positioned.fill(child: MediaOverlay(kind: kind)),
                  ],
                ),
              ),
          ],
        ),
      ),
    },
  );
}
