import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'golden_themes.dart';
import 'test_images.dart';

/// The deterministic media stand-in for image-bearing scenarios.
final ImageProvider<Object> goldenPhoto = grayPixelImage;

/// A dark backdrop for parts drawn over media (reels, stories, live).
class GoldenMediaBackdrop extends StatelessWidget {
  const GoldenMediaBackdrop({
    required this.child,
    this.width = 361,
    this.height,
    super.key,
  });

  final Widget child;
  final double width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFF3A4358),
      padding: const EdgeInsets.all(8),
      child: child,
    );
  }
}

/// Registers one themed golden whose every scenario is drawn on iOS and on
/// Android (the Figma `Platform` axis), Light and Dark: four renders per
/// part. [scenarios] maps a state name to its widget.
void platformGoldenTest(
  String description, {
  required String fileName,
  required Map<String, Widget Function()> scenarios,
  double width = 393,
  int columns = 2,
  PumpAction pumpBeforeTest = onlyPumpAndSettle,
}) {
  themedGoldenTest(
    description,
    fileName: fileName,
    pumpBeforeTest: pumpBeforeTest,
    builder: () => GoldenTestGroup(
      columns: columns,
      children: <Widget>[
        for (final entry in scenarios.entries)
          for (final platform in AppPlatform.values)
            GoldenTestScenario(
              name: '${entry.key} · ${platform.name}',
              child: Builder(
                builder: (context) => Theme(
                  data: Theme.of(context).copyWith(
                    platform: platform.isIos
                        ? TargetPlatform.iOS
                        : TargetPlatform.android,
                  ),
                  child: SizedBox(width: width, child: entry.value()),
                ),
              ),
            ),
      ],
    ),
  );
}
