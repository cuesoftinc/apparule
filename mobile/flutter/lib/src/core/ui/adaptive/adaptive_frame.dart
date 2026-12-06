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
    this.platform,
    this.dim = false,
    super.key,
  });

  final AdaptiveSpec spec;
  final Widget child;

  /// The rail, drawn over the ground at the left; an empty box when [spec]
  /// has none.
  final Widget rail;
  final AppPlatform? platform;

  /// A modal sheet is open: the ground and rail dim with the column.
  final bool dim;

  /// How far content starts from the left edge once the rail is drawn.
  static double clearFor(AdaptiveSpec spec, {required bool ios}) {
    if (!spec.rail) return 0;
    return ios
        ? AdaptiveMetrics.railClearIos
        : AdaptiveMetrics.railClearAndroid;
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
    final available = size.width - clear;
    final column = spec.kind == AdaptiveFrameKind.column && framed;
    final width = column
        ? (spec.columnWidth ??
              AdaptiveMetrics.columnWidth(size.width, available))
        : available;
    final contentWidth = width < available ? width : available;
    final inner = media.copyWith(size: Size(contentWidth, size.height));
    final columnLeft = clear + (available - contentWidth) / 2;
    final ground = !framed
        ? null
        : spec.immersive
        ? colors.bgImmersive
        : colors.bgGround;
    return WindowInfo(
      size: size,
      child: ColoredBox(
        color: ground ?? const Color(0x00000000),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.only(left: clear),
              child: Align(
                child: SizedBox(
                  width: contentWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: column ? colors.bgSurface : null,
                      border: column
                          ? Border.symmetric(
                              vertical: BorderSide(color: colors.lineHairline),
                            )
                          : null,
                    ),
                    child: MediaQuery(data: inner, child: child),
                  ),
                ),
              ),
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
          ],
        ),
      ),
    );
  }
}
