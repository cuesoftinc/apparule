import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show
        CNGlassAppearance,
        LiquidGlassConfig,
        LiquidGlassContainer,
        PlatformVersion;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// How far above the screen's bottom edge a resting floating bar sits: the
/// safe-area inset less the dip [AppLayoutTokens.barSafeOverlap] the bar
/// makes into it, never under [AppLayoutTokens.barBottom].
double floatingBarRestOffset(BuildContext context) => math.max(
  AppLayoutTokens.barBottom,
  MediaQuery.viewPaddingOf(context).bottom - AppLayoutTokens.barSafeOverlap,
);

/// The system Liquid Glass look for the app's own theme: dark glass in Dark,
/// light glass in Light, whatever the phone's own setting says (the default
/// `adaptive` follows the phone, not the app's theme switch).
LiquidGlassConfig nativeGlassConfig(BuildContext context) => LiquidGlassConfig(
  interactive: true,
  appearance: Theme.of(context).brightness == Brightness.dark
      ? CNGlassAppearance.dark
      : CNGlassAppearance.light,
);

/// FloatingGlass — the surface of the bars that float at an edge: the tab
/// bar, the top bar chips and the composers over full-bleed media. Content
/// shows through and around it; nothing is drawn under it (no fade, slab or
/// scrim). Footers, action bars and composers on a page are docked, never
/// glass (`DockedFooterHost`).
///
/// iOS 26: the system's Liquid Glass when [native] (a bar of fixed size);
/// older iOS and every [native] false bar: a backdrop blur with the glass
/// tint and rim. Android: a solid pill with a soft shadow and no blur (R113,
/// Material 3 Expressive floating bar). [media] is the dark glass over photos
/// and video.
class FloatingGlass extends StatelessWidget {
  const FloatingGlass({
    required this.child,
    this.radius,
    this.media = false,
    this.native = false,
    this.shadow = true,
    this.fill,
    this.platform,
    super.key,
  });

  final Widget child;

  /// The corner radius; a full pill when null.
  final BorderRadius? radius;

  /// Over full-bleed media: dark glass on iOS, the immersive ground on Android.
  final bool media;

  /// iOS 26 only: draw the system Liquid Glass. The child must have a fixed
  /// size.
  final bool native;

  /// The soft float shadow; off for glass that already sits on a shadowed bar.
  final bool shadow;

  /// A solid grey for a field-like pill (the composers): the fill on Android,
  /// the glass tint on iOS, with no rim.
  final Color? fill;
  final AppPlatform? platform;

  /// How much of a [fill] shows over the blur on iOS.
  static const double _fillGlass = 0.78;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final shape = radius ?? BorderRadius.circular(context.appRadii.full);
    final ios = AppPlatform.resolve(context, platform).isIos;
    final shadows = shadow
        ? <BoxShadow>[
            BoxShadow(
              color: colors.overlayShadow,
              blurRadius: AppElevationTokens.floatBlur,
              spreadRadius: AppElevationTokens.floatSpread,
              offset: const Offset(0, AppElevationTokens.floatY),
            ),
          ]
        : const <BoxShadow>[];
    if (!ios) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: media ? colors.bgImmersive : (fill ?? colors.bgSurface),
          borderRadius: shape,
          border: fill == null || media
              ? Border.all(color: colors.lineHairline)
              : null,
          boxShadow: shadows,
        ),
        child: child,
      );
    }
    final useNative =
        native &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        PlatformVersion.isIOS26OrLater;
    if (useNative) {
      // The native glass is dropped for a frame while a modal is up, before
      // the platform view is ready and when it is rebuilt as the bar
      // tightens; the rim and shadow under it keep the pill drawn through
      // those, so the bar never shows as bare icons.
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  boxShadow: shadows,
                  border: Border.all(
                    color: media ? colors.glassRim : colors.glassEdge,
                  ),
                ),
              ),
            ),
          ),
          LiquidGlassContainer(
            config: nativeGlassConfig(context),
            child: child,
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: media ? AppGlassTokens.blurMedia : AppGlassTokens.blur,
            sigmaY: media ? AppGlassTokens.blurMedia : AppGlassTokens.blur,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: media
                  ? colors.mediaPill
                  : (fill?.withValues(alpha: _fillGlass) ?? colors.glassTint),
              borderRadius: shape,
              border: fill != null && !media
                  ? null
                  : Border.all(
                      color: media ? colors.glassRim : colors.glassEdge,
                    ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
