import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/under_review_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

final DateTime _pinned = DateTime.utc(2026, 7, 22, 12);

/// One feed or discovery page on the iPad (C84): the whole window in
/// portrait and in landscape, both themes.
void _ipadGolden(
  String name,
  String fileName,
  Widget screen, {
  List<Override> overrides = const <Override>[],
  SafetyRepositoryFake? safety,
  String path = '/',
}) {
  GoldenTestScenario scenario(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      screen,
      size: size,
      path: path,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: PostRepositoryFake(now: () => _pinned),
      safetyRepository: safety,
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => _pinned,
        ),
        ...overrides,
      ],
    ),
  );
  themedGoldenTest(
    name,
    fileName: fileName,
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[...adaptiveScenarios(scenario)],
    ),
  );
}

void main() {
  _ipadGolden('HomeScreen iPad', 'ipad_home_screen', const HomeScreen());
  _ipadGolden(
    'ExploreScreen iPad',
    'ipad_explore_screen',
    const ExploreScreen(),
    path: '/discover',
  );
  _ipadGolden(
    'PostDetailScreen iPad',
    'ipad_post_detail_screen',
    const PostDetailScreen(postId: 'post-iyabo-agbada-royal'),
    path: '/post/post-iyabo-agbada-royal',
  );
  _ipadGolden(
    'UnderReviewScreen iPad',
    'ipad_under_review_screen',
    const UnderReviewScreen(id: 'rv-1'),
    path: '/under-review/rv-1',
    safety: SafetyRepositoryFake()
      ..reviewItems['rv-1'] = ReviewItem(
        id: 'rv-1',
        title: 'Ivory mermaid gown, first fitting',
        postedAt: DateTime.utc(2026, 7, 22, 9),
        imageUrl: '/social/looks/adaora-ivory-mermaid.jpg',
      ),
  );
  _ipadGolden(
    'TryOnScreen iPad',
    'ipad_try_on_screen',
    const TryOnScreen(postId: 'post-iyabo-agbada-royal'),
    overrides: <Override>[
      bodyRepositoryProvider.overrideWithValue(const BodyRepositoryFake()),
      tryOnStageSurfaceProvider.overrideWithValue(
        (context, spec) => const SizedBox.expand(),
      ),
    ],
  );
}
