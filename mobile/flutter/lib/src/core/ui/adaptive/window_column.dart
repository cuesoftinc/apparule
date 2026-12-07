import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:material_ui/material_ui.dart';

/// A standard content column centred on the whole window, drawn inside a
/// region frame (the area right of the rail): the iPad frames of a list
/// with nothing to open beside it (Loading, Empty, Error).
class WindowColumn extends StatelessWidget {
  const WindowColumn({required this.child, this.platform, super.key});

  final Widget child;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final window = context.windowSize;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final clear = AdaptiveMetrics.railClear(ios: ios);
    final width = AdaptiveMetrics.columnWidth(window.width, clear);
    final left = ((window.width - width) / 2 - clear).clamp(
      0.0,
      double.infinity,
    );
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(left: left),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: MediaQuery(
            data: media.copyWith(size: Size(width, media.size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}
