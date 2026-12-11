import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:material_ui/material_ui.dart';

/// A window every iPad and tablet golden renders in.
typedef GoldenWindow = ({String name, Size size, AppPlatform platform});

/// The windows of C84: the iPad (floating iOS pill rail) at the mini and the
/// 11 inch in both orientations, and the Android tablet (docked rail) at
/// 800 by 1280 and 1280 by 800.
const List<GoldenWindow> adaptiveGoldenWindows = <GoldenWindow>[
  (name: 'iPad 744x1133', size: Size(744, 1133), platform: AppPlatform.ios),
  (name: 'iPad 834x1194', size: Size(834, 1194), platform: AppPlatform.ios),
  (name: 'iPad 1133x744', size: Size(1133, 744), platform: AppPlatform.ios),
  (name: 'iPad 1194x834', size: Size(1194, 834), platform: AppPlatform.ios),
  (
    name: 'Android 800x1280',
    size: Size(800, 1280),
    platform: AppPlatform.android,
  ),
  (
    name: 'Android 1280x800',
    size: Size(1280, 800),
    platform: AppPlatform.android,
  ),
];

/// The platform of a golden window: the Android tablets are the two Android
/// sizes, every other window an iPad.
AppPlatform goldenPlatformFor(Size size) => adaptiveGoldenWindows
    .firstWhere(
      (w) => w.size == size,
      orElse: () => adaptiveGoldenWindows.first,
    )
    .platform;

/// One scenario per window, named by it: the list a golden group holds.
List<GoldenTestScenario> adaptiveScenarios(
  GoldenTestScenario Function(String label, Size size) scenario,
) => <GoldenTestScenario>[
  for (final w in adaptiveGoldenWindows) scenario(w.name, w.size),
];

/// Frames [screen] the way the app does at [size]: inside the real
/// [AdaptiveFrame] with the ground and the rail [path] gets, on the window's
/// platform. A compact window returns [screen] untouched.
Widget adaptiveFrame(Widget screen, Size size, {String path = '/'}) {
  final windowClass = WindowClass.of(size);
  if (windowClass.isCompact) return screen;
  final spec = adaptiveSpecFor(path, windowClass);
  final platform = goldenPlatformFor(size);
  return Builder(
    builder: (context) => Theme(
      data: Theme.of(context).copyWith(
        platform: platform.isIos ? TargetPlatform.iOS : TargetPlatform.android,
      ),
      child: AdaptiveFrame(
        spec: spec,
        platform: platform,
        rail: spec.rail
            ? Align(
                alignment: Alignment.centerLeft,
                child: Material(
                  type: MaterialType.transparency,
                  child: AppSideRail(
                    active: spec.active,
                    onSelect: (_) {},
                    onMedia: spec.immersive,
                    platform: platform,
                  ),
                ),
              )
            : const SizedBox.shrink(),
        child: screen,
      ),
    ),
  );
}
