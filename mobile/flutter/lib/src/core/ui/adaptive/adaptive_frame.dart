import 'package:apparule/src/core/theme/tokens/color_tokens.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/sheet.dart' show kModalDim;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Frames the router for medium and expanded windows: the ground, the rail
/// slot and the content region beside it. The tree keeps one shape at every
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
  static double clearFor(
    AdaptiveSpec spec, {
    required bool ios,
    double leftInset = 0,
  }) {
    if (!spec.rail) return 0;
    return AdaptiveMetrics.railClear(ios: ios, leftInset: leftInset);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final windowClass = WindowClass.of(size);
    final ios = AppPlatform.resolve(context, platform).isIos;
    final colors = context.appColors;
    final framed = !windowClass.isCompact;
    final leftInset = ios || !spec.rail || !framed ? 0.0 : media.padding.left;
    final clear = clearFor(spec, ios: ios, leftInset: leftInset);
    // The content is everything right of the rail (C84); cutouts and bars
    // at the window's left reach it only with no rail over them.
    final contentWidth = size.width - clear;
    final contentLeft = clear;
    final inner = media.copyWith(
      size: Size(contentWidth, size.height),
      padding: _clipLeft(media.padding, contentLeft),
      viewPadding: _clipLeft(media.viewPadding, contentLeft),
    );
    final ground = !framed
        ? null
        : spec.immersive
        // The immersive ground is the dark theme's in Light too, so the
        // strip under the rail is the shade of the player beside it.
        ? AppColorTokensDark.bgImmersive
        : spec.grey
        ? colors.bgGround
        : colors.bgSurface;
    return WindowInfo(
      size: size,
      leftInset: leftInset,
      child: ColoredBox(
        color: ground ?? AppFixedColors.clear,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            PositionedDirectional(
              start: contentLeft,
              top: 0,
              bottom: 0,
              width: contentWidth,
              child: MediaQuery(data: inner, child: child),
            ),
            rail,
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: dim && framed ? contentLeft : 0,
              child: const IgnorePointer(child: ColoredBox(color: kModalDim)),
            ),
            modalHost,
          ],
        ),
      ),
    );
  }
}

/// [padding] less what a content frame [left] clear of the window's left
/// edge no longer meets.
EdgeInsets _clipLeft(EdgeInsets padding, double left) =>
    padding.copyWith(left: (padding.left - left).clamp(0, padding.left));
