import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/under_review_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// The phone Try On with a body on the stage and the phone Under Review,
/// both themes: the phone layouts the iPad pages (C84) must leave as they
/// are.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);
  final clock = clockProvider.overrideWith(
    (ref) =>
        () => pinned,
  );

  themedGoldenTest(
    'TryOnScreen phone with a body',
    fileName: 'phone_try_on_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'loaded stage',
          child: screenFrame(
            const TryOnScreen(postId: 'post-iyabo-agbada-royal'),
            authRepository: AuthRepositoryFake(
              initialSession: AuthRepositoryFake.seedSession,
            ),
            postRepository: PostRepositoryFake(now: () => pinned),
            overrides: <Override>[
              clock,
              bodyRepositoryProvider.overrideWithValue(
                const BodyRepositoryFake(),
              ),
              tryOnStageSurfaceProvider.overrideWithValue(
                (context, spec) => const SizedBox.expand(),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'UnderReviewScreen phone',
    fileName: 'phone_under_review_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'in review',
          child: screenFrame(
            const UnderReviewScreen(id: 'rv-1'),
            authRepository: AuthRepositoryFake(
              initialSession: AuthRepositoryFake.seedSession,
            ),
            safetyRepository: SafetyRepositoryFake()
              ..reviewItems['rv-1'] = ReviewItem(
                id: 'rv-1',
                title: 'Ivory mermaid gown, first fitting',
                postedAt: DateTime.utc(2026, 7, 22, 9),
                imageUrl: '/social/looks/adaora-ivory-mermaid.jpg',
              ),
            overrides: <Override>[clock],
          ),
        ),
      ],
    ),
  );
}
