import 'dart:async';

import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// The model answers nothing, or never answers: the placeholder rows and
/// the empty rows of Category and Tags.
class _Suggestions extends PostRepositoryFake {
  _Suggestions({required this.never});

  final bool never;

  @override
  Future<TagSuggestion> suggestTags({
    required List<PostMedia> media,
    required String caption,
  }) => never
      ? Completer<TagSuggestion>().future
      : Future<TagSuggestion>.value(TagSuggestion.none);
}

/// C15 composer (canvas 551:2866 empty / 551:4152 ready / 552:2
/// uploading) — the three CTA states over the media grid, caption and
/// snapshot-attach toggle, both themes. The draft is screen-local, so
/// the ready/uploading cells pre-arrange it through the golden seams;
/// tiles render the bundled §6 demo pool (what the fake picker serves).
/// The uploading cell hosts the loading CTA's spinner, so the group
/// pumps bounded frames instead of settling.
void main() {
  const caption =
      'Agbada set — brocade, relaxed fit, made to your measurements.';
  const media = <PickedMedia>[
    PickedMedia(
      url: '/social/looks/adaora-lace-aso-ebi.jpg',
      sizeBytes: 512 * 1024,
      mimeType: 'image/jpeg',
    ),
    PickedMedia(
      url: '/social/looks/iyabo-agbada-royal.jpg',
      sizeBytes: 512 * 1024,
      mimeType: 'image/jpeg',
    ),
    PickedMedia(
      url: '/social/looks/aisha-linen-kaftan.jpg',
      sizeBytes: 512 * 1024,
      mimeType: 'image/jpeg',
    ),
  ];

  themedGoldenTest(
    'ComposerScreen states',
    fileName: 'composer_screen',
    pumpBeforeTest: precacheThenFrame,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'empty — dashed add-zone, Post disabled',
          child: screenFrame(const ComposerScreen()),
        ),
        GoldenTestScenario(
          name:
              'ready — 3 tiles, caption, suggested audience and tags, Post armed',
          child: screenFrame(
            const ComposerScreen(initialMedia: media, initialCaption: caption),
          ),
        ),
        GoldenTestScenario(
          name: 'suggesting — Category and Tags rows as placeholders',
          child: screenFrame(
            const ComposerScreen(initialMedia: media, initialCaption: caption),
            postRepository: _Suggestions(never: true),
          ),
        ),
        GoldenTestScenario(
          name: 'no suggestion — audience and vocabulary to fill by hand',
          child: screenFrame(
            const ComposerScreen(initialMedia: media, initialCaption: caption),
            postRepository: _Suggestions(never: false),
          ),
        ),
        GoldenTestScenario(
          name: 'uploading — per-tile strips, loading CTA, locked inputs',
          child: screenFrame(
            const ComposerScreen(
              initialMedia: media,
              initialCaption: caption,
              debugUploading: true,
            ),
          ),
        ),
      ],
    ),
  );
}
