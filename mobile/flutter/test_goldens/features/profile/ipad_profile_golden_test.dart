import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/sheet.dart' show kModalDim;
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

final DateTime _pinned = DateTime.utc(2026, 7, 22, 12);

/// One profile page on every iPad and tablet window (C84), inside the real
/// AdaptiveFrame with its rail: both themes.
void _profileGolden(
  String name,
  String fileName,
  Widget screen, {
  required String path,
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
      profileRepository: ProfileRepositoryFake(now: () => _pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => _pinned,
        ),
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
  _profileGolden(
    'ProfileScreen iPad',
    'ipad_profile_screen',
    const ProfileScreen(),
    path: '/profile',
  );
  _profileGolden(
    'PublicProfileScreen iPad',
    'ipad_public_profile_screen',
    const PublicProfileScreen(username: 'maisonadaora'),
    path: '/profile/maisonadaora',
  );
  // The Followers card over the dimmed profile (a medium or expanded
  // window).
  _profileGolden(
    'FollowListScreen iPad',
    'ipad_follow_list_screen',
    const Stack(
      fit: StackFit.expand,
      children: <Widget>[
        PublicProfileScreen(username: 'maisonadaora'),
        ColoredBox(color: kModalDim),
        FollowListScreen(
          username: 'maisonadaora',
          initialKind: FollowListKind.followers,
          card: true,
        ),
      ],
    ),
    path: '/profile/maisonadaora/followers',
  );
}
