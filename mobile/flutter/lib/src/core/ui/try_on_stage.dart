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

  /// The read-out's top-left on a stage drawn [scale] times its canvas: the
  /// read-out keeps its designed size and its place against the end of its
  /// leader, which moves with the figure.
  Offset readoutAt(double scale) {
    if (leader.isEmpty) return readoutOrigin * scale;
    final end = leader.last;
    return end * scale + (readoutOrigin - end);
  }

  /// [leader] on a stage drawn [scale] times its canvas.
  List<Offset> leaderAt(double scale) => <Offset>[
    for (final point in leader) point * scale,
  ];

  /// [ring] on a figure drawn [scale] times its size.
  Rect ringAt(double scale) => Rect.fromLTRB(
    ring.left * scale,
    ring.top * scale,
    ring.right * scale,
    ring.bottom * scale,
  );
}

/// AppTryOnStage — the Figma `Art · Try-On Stage` (29:552): the try-on
/// render on a turntable with a flat fit ring per region, leader lines to
/// fit read-outs and the "Fit Preview" tag. The 353 x 400 canvas is centred
/// in the width it is given; the figure sits at (12, 36) and is 150 x 330.
///
/// [scale] grows the canvas, the figure, its rings, the turntable and the
/// leaders (the iPad stage, C84); the read-outs and the tag keep their
/// designed type size and sit against their leaders' ends.
class AppTryOnStage extends StatelessWidget {
  const AppTryOnStage({
    required this.callouts,
    this.image,
    this.previewLabel = 'Fit Preview',
    this.semanticLabel,
    this.scale = 1,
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

  /// How many times its canvas the stage is drawn; 1 on a phone.
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final size = canvas * scale;
    final figure = figureSize * scale;

    return Container(
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Align(
        child: SizedBox(
          width: size.width - 2,
          height: size.height - 2,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              PositionedDirectional(
                start: figureOrigin.dx * scale,
                top: figureOrigin.dy * scale,
                width: figure.width,
                height: figure.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    AppPhotoSlot(
                      image: image,
                      width: figure.width,
                      height: figure.height,
                      semanticLabel: semanticLabel,
                    ),
                    for (final callout in callouts)
                      AppFitRing(
                        bounds: callout.ringAt(scale),
                        fit: callout.fit,
                        tinted: callout.fit == AppFit.tight,
                      ),
                  ],
                ),
              ),
              PositionedDirectional(
                start: scale,
                top: 356 * scale,
                child: AppTurntable(width: 170 * scale, height: 20 * scale),
              ),
              for (final callout in callouts) ...<Widget>[
                Positioned.fill(
                  child: AppLeader(
                    points: callout.leaderAt(scale),
                    color: callout.fit == AppFit.tight
                        ? colors.stateTight
                        : colors.stateFits,
                  ),
                ),
                PositionedDirectional(
                  start: callout.readoutAt(scale).dx,
                  top: callout.readoutAt(scale).dy,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: size.width - 2 - callout.readoutAt(scale).dx,
                    ),
                    child: AppFitReadout(
                      title: callout.title,
                      detail: callout.detail,
                      fit: callout.fit,
                    ),
                  ),
                ),
              ],
              PositionedDirectional(
                end: 12,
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
