import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/sheet.dart' show kModalDim;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Frames the router for medium and expanded windows: the ground, the rail
/// slot and the content column or region. The tree keeps one shape at every
/// window class (only numbers change), so the navigator underneath keeps its
/// state through rotation and window resizes. Compact windows get the phone
/// layout with nothing around it.
class AdaptiveFrame extends StatelessWidget {
  const AdaptiveFrame({
    required this.spec,
    required this.child,
    required this.rail,
    this.modalHost = const SizedBox.shrink(),
    this.platform,
    this.dim = false,
    super.key,
  });

  final AdaptiveSpec spec;
  final Widget child;

  /// The rail, drawn over the ground at the left; an empty box when [spec]
  /// has none.
  final Widget rail;

  /// The window-wide layer sheets and dialogs open on, over everything else.
  final Widget modalHost;
  final AppPlatform? platform;

  /// A modal sheet is open: the ground and rail dim with the column.
  final bool dim;

  /// How far content starts from the left edge once the rail is drawn.
  static double clearFor(AdaptiveSpec spec, {required bool ios}) {
    if (!spec.rail) return 0;
    return AdaptiveMetrics.railClear(ios: ios);
  }

  /// A column frame's width in a window [windowWidth] wide whose rail ends
  /// at [clear]: never under the rail.
  static double columnWidthFor(
    AdaptiveSpec spec,
    double windowWidth,
    WindowClass windowClass,
    double clear,
  ) {
    return switch (spec.column) {
      AdaptiveColumn.standard => AdaptiveMetrics.columnWidth(
        windowWidth,
        clear,
      ),
      AdaptiveColumn.discover => AdaptiveMetrics.discoverWidth(
        windowWidth,
        windowClass,
        clear,
      ),
      AdaptiveColumn.post =>
        windowClass.isExpanded
            ? AdaptiveMetrics.postWidth(windowWidth, clear)
            : AdaptiveMetrics.columnWidth(windowWidth, clear),
    };
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final windowClass = WindowClass.of(size);
    final ios = AppPlatform.resolve(context, platform).isIos;
    final colors = context.appColors;
    final framed = !windowClass.isCompact;
    final clear = clearFor(spec, ios: ios);
    final column = spec.kind == AdaptiveFrameKind.column && framed;
    // A column is centred on the whole window, the rail floating over the
    // margin; a region is everything right of the rail.
    final contentWidth = column
        ? columnWidthFor(spec, size.width, windowClass, clear)
        : size.width - clear;
    final post =
        column && spec.column == AdaptiveColumn.post && windowClass.isExpanded;
    final columnLeft = post
        ? AdaptiveMetrics.postLeft(size.width, contentWidth)
        : column
        ? (size.width - contentWidth) / 2
        : clear;
    final inner = media.copyWith(size: Size(contentWidth, size.height));
    final ground = !framed
        ? null
        : spec.immersive
        ? colors.bgImmersive
        : spec.grey
        ? colors.bgGround
        : colors.bgSurface;
    return WindowInfo(
      size: size,
      child: ColoredBox(
        color: ground ?? const Color(0x00000000),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned(
              left: columnLeft,
              top: 0,
              bottom: 0,
              width: contentWidth,
              child: MediaQuery(data: inner, child: child),
            ),
            rail,
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: dim && framed ? columnLeft : 0,
              child: const IgnorePointer(child: ColoredBox(color: kModalDim)),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: dim && framed ? size.width - columnLeft - contentWidth : 0,
              child: const IgnorePointer(child: ColoredBox(color: kModalDim)),
            ),
            modalHost,
          ],
        ),
      ),
    );
  }
}
