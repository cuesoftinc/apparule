import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import 'pump_app.dart';

/// One render of a screen: the Figma `Platform` axis crossed with Light or
/// Dark.
typedef ScreenVariant = ({
  String name,
  TargetPlatform platform,
  ThemeMode mode,
});

/// iOS and Android, each in Light and Dark — the four drawings a Figma frame
/// exists in.
const List<ScreenVariant> kScreenVariants = <ScreenVariant>[
  (name: 'iOS Light', platform: TargetPlatform.iOS, mode: ThemeMode.light),
  (name: 'iOS Dark', platform: TargetPlatform.iOS, mode: ThemeMode.dark),
  (
    name: 'Android Light',
    platform: TargetPlatform.android,
    mode: ThemeMode.light,
  ),
  (
    name: 'Android Dark',
    platform: TargetPlatform.android,
    mode: ThemeMode.dark,
  ),
];

extension PumpVariant on WidgetTester {
  /// Pumps [widget] like [pumpApp] with the theme platform and brightness of
  /// [variant] on a phone-sized view.
  Future<void> pumpVariant(
    Widget widget,
    ScreenVariant variant, {
    ProfileRepository? profileRepository,
    NotificationRepository? notificationRepository,
    PostRepository? postRepository,
    SafetyRepository? safetyRepository,
    List<Override> overrides = const <Override>[],
    Size size = const Size(400, 900),
    bool reducedMotion = false,
  }) async {
    view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    await pumpApp(
      Builder(
        builder: (context) => Theme(
          data: Theme.of(context).copyWith(platform: variant.platform),
          child: widget,
        ),
      ),
      themeMode: variant.mode,
      reducedMotion: reducedMotion,
      profileRepository: profileRepository,
      notificationRepository: notificationRepository,
      postRepository: postRepository,
      safetyRepository: safetyRepository,
      overrides: overrides,
    );
    await pumpAndSettle();
  }
}
