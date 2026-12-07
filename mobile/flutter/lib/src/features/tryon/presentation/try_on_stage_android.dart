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
/// inside the card border.
class TryOnStageAndroid extends StatelessWidget {
  const TryOnStageAndroid({
    required this.callouts,
    required this.previewLabel,
    this.image,
    this.semanticLabel,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    return Container(
      width: canvas.width,
      height: canvas.height,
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
            rect: figureOrigin & figureSize,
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
          Positioned(
            left: turntableOrigin.dx,
            top: turntableOrigin.dy,
            child: const AppTurntable(),
          ),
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
              child: AppFitReadout(
                title: callout.title,
                detail: callout.detail,
                fit: callout.fit,
              ),
            ),
          ],
          Positioned(
            left: previewLeft,
            top: 13,
            child: AppBadge(label: previewLabel, kind: AppBadgeKind.preview3d),
          ),
        ],
      ),
    );
  }
}
