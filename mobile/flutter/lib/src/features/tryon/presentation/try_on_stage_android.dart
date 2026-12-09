import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/try_on_stage.dart';
import 'package:material_ui/material_ui.dart';

/// The Android drawing of the Figma `Art · Try-On Stage` (37:596): a 372 x
/// 500 card with the figure at (20.5, 85). The shared [AppTryOnStage] draws
/// the iOS frame only (353 x 400, figure at (12, 36)); this keeps the same
/// parts and takes the Android frame's coordinates, which are the ones
/// inside the card border. [scale] grows the card, the figure and the
/// leaders as [AppTryOnStage.scale] does; the read-outs and the tag keep
/// their designed size.
class TryOnStageAndroid extends StatelessWidget {
  const TryOnStageAndroid({
    required this.callouts,
    required this.previewLabel,
    this.image,
    this.semanticLabel,
    this.scale = 1,
    super.key,
  });

  static const Size canvas = Size(372, 500);
  static const Offset figureOrigin = Offset(20.5, 85);
  static const Size figureSize = Size(150, 330);
  static const Offset turntableOrigin = Offset(10.5, 405);
  static const double previewLeft = 269;

  final List<AppTryOnCallout> callouts;
  final String previewLabel;
  final ImageProvider<Object>? image;
  final String? semanticLabel;

  /// How many times its canvas the card is drawn; 1 on a phone.
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final size = canvas * scale;
    final figure = figureSize * scale;

    return Container(
      width: size.width,
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fromRect(
            rect: figureOrigin * scale & figure,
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
            start: turntableOrigin.dx * scale,
            top: turntableOrigin.dy * scale,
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
              child: AppFitReadout(
                title: callout.title,
                detail: callout.detail,
                fit: callout.fit,
              ),
            ),
          ],
          // The tag keeps its designed distance from the card's right edge.
          PositionedDirectional(
            start: size.width - (canvas.width - previewLeft),
            top: 13,
            child: AppBadge(label: previewLabel, kind: AppBadgeKind.preview3d),
          ),
        ],
      ),
    );
  }
}
