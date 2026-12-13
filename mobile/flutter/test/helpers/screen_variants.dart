import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// One of the four Figma page variants every screen is checked in: the
/// platform (iOS and Android frames differ) and the colour mode.
typedef ScreenVariant = ({
  String name,
  TargetPlatform platform,
  ThemeMode mode,
});

const List<ScreenVariant> screenVariants = <ScreenVariant>[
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

/// Draws [child] with the theme platform [platform], so every component
/// resolves its iOS or Android drawing.
Widget onPlatform(TargetPlatform platform, Widget child) => Builder(
  builder: (context) => Theme(
    data: Theme.of(context).copyWith(platform: platform),
    child: child,
  ),
);

/// Asserts the pumped screen threw nothing and overflowed nowhere.
void expectCleanFrame(WidgetTester tester) {
  expect(tester.takeException(), isNull);
}
