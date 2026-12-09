import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:material_ui/material_ui.dart';

/// One measured region on the try-on figure: its ring on the figure, the
/// elbow leader to its read-out and the read-out itself.
@immutable
class AppTryOnCallout {
  const AppTryOnCallout({
    required this.title,
    required this.detail,
    required this.ring,
    required this.leader,
    required this.readoutOrigin,
    this.fit = AppFit.fits,
  });

  /// "Fits You" or "Tight at Hips".
  final String title;

  /// "Bust · 36.5 in".
  final String detail;
  final AppFit fit;

  /// The ring bounds, in the figure's coordinates.
  final Rect ring;

  /// The leader polyline, in the stage canvas coordinates.
  final List<Offset> leader;

  /// Top-left of the read-out card, in the stage canvas coordinates.
  final Offset readoutOrigin;
}

/// AppTryOnStage — the Figma `Art · Try-On Stage` (29:552): the try-on
/// render on a turntable with a flat fit ring per region, leader lines to
/// fit read-outs and the "Fit Preview" tag. The 353 x 400 canvas is centred
/// in the width it is given; the figure sits at (12, 36) and is 150 x 330.
class AppTryOnStage extends StatelessWidget {
  const AppTryOnStage({
    required this.callouts,
    this.image,
    this.previewLabel = 'Fit Preview',
    this.semanticLabel,
    super.key,
  });

  static const Size canvas = Size(353, 400);
  static const Offset figureOrigin = Offset(12, 36);
  static const Size figureSize = Size(150, 330);

  final List<AppTryOnCallout> callouts;
  final ImageProvider? image;

  /// The corner tag, exactly as Figma draws it.
  final String previewLabel;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    return Container(
      height: canvas.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Align(
        child: SizedBox(
          width: canvas.width - 2,
          height: canvas.height - 2,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                left: figureOrigin.dx,
                top: figureOrigin.dy,
                width: figureSize.width,
                height: figureSize.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    AppPhotoSlot(
                      image: image,
                      width: figureSize.width,
                      height: figureSize.height,
                      semanticLabel: semanticLabel,
                    ),
                    for (final callout in callouts)
                      AppFitRing(
                        bounds: callout.ring,
                        fit: callout.fit,
                        tinted: callout.fit == AppFit.tight,
                      ),
                  ],
                ),
              ),
              const Positioned(left: 1, top: 356, child: AppTurntable()),
              for (final callout in callouts) ...<Widget>[
                Positioned.fill(
                  child: AppLeader(
                    points: callout.leader,
                    color: callout.fit == AppFit.tight
                        ? colors.stateTight
                        : colors.stateFits,
                  ),
                ),
                Positioned(
                  left: callout.readoutOrigin.dx,
                  top: callout.readoutOrigin.dy,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: canvas.width - 2 - callout.readoutOrigin.dx,
                    ),
                    child: AppFitReadout(
                      title: callout.title,
                      detail: callout.detail,
                      fit: callout.fit,
                    ),
                  ),
                ),
              ],
              Positioned(
                right: 12,
                top: 13,
                child: AppBadge(
                  label: previewLabel,
                  kind: AppBadgeKind.preview3d,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
