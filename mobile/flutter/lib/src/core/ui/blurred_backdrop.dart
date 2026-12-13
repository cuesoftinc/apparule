import 'dart:ui' as ui;

import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// How the blurred picture is dimmed: [dark] the overlay scrim (a camera or
/// story window), [light] a thinner scrim that keeps the picture's colours,
/// [ground] the page's own surface over a raised ground (a whole post
/// picture).
enum BackdropScrim { dark, light, ground }

/// BlurredBackdrop — a picture ([child]) blurred to fill its box and dimmed,
/// so the sides of a card on top show the scene rather than bare ground.
/// Never takes a tap or a screen reader's attention.
class BlurredBackdrop extends StatelessWidget {
  const BlurredBackdrop({
    required this.child,
    this.scrim = BackdropScrim.dark,
    super.key,
  });

  /// The one blur, in logical pixels.
  static const double sigma = 40;

  final Widget child;
  final BackdropScrim scrim;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (scrim == BackdropScrim.ground)
                ColoredBox(color: colors.bgRaised),
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: child,
              ),
              ColoredBox(
                color: switch (scrim) {
                  BackdropScrim.dark => colors.overlayScrim.withValues(
                    alpha: 0.45,
                  ),
                  BackdropScrim.light => colors.overlayScrim.withValues(
                    alpha: 0.3,
                  ),
                  BackdropScrim.ground => colors.bgSurface.withValues(
                    alpha: 0.4,
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
