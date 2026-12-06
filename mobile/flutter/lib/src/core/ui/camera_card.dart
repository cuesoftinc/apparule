import 'dart:math' as math;

import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The rounded card a camera lives in on a medium or expanded window (the
/// iPad Story and Reel Capture frames): the Camera Chrome at its native 852
/// high, [portraitWidth] wide in portrait; in landscape the 393 by 852
/// chrome rescaled to the window's height less 24 either side. [builder]
/// draws the viewfinder and chrome over the [Size] it is given.
class CameraCard extends StatelessWidget {
  const CameraCard({
    required this.portraitWidth,
    required this.builder,
    super.key,
  });

  static const double radius = 20;
  static const double _native = 852;

  final double portraitWidth;
  final Widget Function(BuildContext context, Size size, double topInset)
  builder;

  @override
  Widget build(BuildContext context) {
    final window = context.windowSize;
    final portrait = window.height > window.width;
    final height = math.min(_native, window.height - 48);
    final width = portrait ? portraitWidth : height * 9 / 19.5;
    final body = portrait
        ? builder(context, Size(width, height), 54)
        : FittedBox(
            child: SizedBox(
              width: 393,
              height: _native,
              child: builder(context, const Size(393, _native), 54),
            ),
          );
    return Center(
      child: SizedBox(
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: ColoredBox(color: context.appColors.overlayScrim, child: body),
        ),
      ),
    );
  }
}
