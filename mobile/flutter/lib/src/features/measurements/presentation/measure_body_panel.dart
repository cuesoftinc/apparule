import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show TryOnPhotoPhase, TryOnTab;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The views the body can be drawn from, front, side and back, when the
/// server stores them (`views` of the newest session).
final FutureProvider<BodyRenders> measureRendersProvider =
    FutureProvider.autoDispose<BodyRenders>((ref) async {
      final body = await ref.watch(bodyRepositoryProvider).currentBody();
      return body?.renders ?? BodyRenders.none;
    });

/// The room round the figure inside its stage, above and below.
const double kMeasureFigureInset = 12;

/// How tall the 3D body stands against the stage's width at most: the camera
/// frames the arms-out figure to the stage, so a stage narrower than this
/// shows a body smaller than itself (the iPad's tall panel), centred.
const double kBody3DFigureAspect = 1.48;

/// The top row of the Measure screen (Figma `Share`, `Photo and 3D`,
/// `More`): Share at the left, the view switch in the middle, More at the
/// right, each in a 44 target.
class MeasureTopBar extends StatelessWidget {
  const MeasureTopBar({
    required this.onShare,
    required this.onMore,
    this.tab,
    this.onTab,
    super.key,
  });

  final VoidCallback? onShare;
  final VoidCallback? onMore;

  /// Photo or 3D; the switch is left out (its room kept) when null, as when
  /// no picture is offered, and drawn disabled while [onTab] is null.
  final TryOnTab? tab;
  final ValueChanged<TryOnTab>? onTab;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppIconButton(
              icon: AppIcons.send,
              semanticLabel: l10n.vaultShare,
              style: AppIconButtonStyle.bare,
              onPressed: onShare,
            ),
          ),
          if (tab != null)
            Semantics(
              container: true,
              label: l10n.measurePortraitViewLabel,
              child: AppSegmentedControl<TryOnTab>(
                segments: <(TryOnTab, String)>[
                  (TryOnTab.photo, l10n.tryOnTabPhoto),
                  (TryOnTab.threeD, l10n.tryOnTab3d),
                ],
                selected: tab,
                onChanged: onTab,
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AppIconButton(
              icon: AppIcons.more,
              semanticLabel: l10n.uiAMore,
              style: AppIconButtonStyle.bare,
              onPressed: onMore,
            ),
          ),
        ],
      ),
    );
  }
}

/// The Front, Side and Back row with the round Reset View at its end (Figma
/// `View` and `Reset View`). [angle] null draws none selected (the 3D body
/// was turned by hand); [enabled] greys the angles the Photo view has no
/// render for.
class MeasureViewRow extends StatelessWidget {
  const MeasureViewRow({
    required this.angle,
    required this.onAngle,
    required this.onReset,
    this.enabled,
    super.key,
  });

  final BodyViewAngle? angle;
  final ValueChanged<BodyViewAngle> onAngle;
  final VoidCallback onReset;
  final bool Function(BodyViewAngle angle)? enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: <Widget>[
        AppSegmentedControl<BodyViewAngle>(
          segments: <(BodyViewAngle, String)>[
            for (final value in BodyViewAngle.values)
              (value, value.label(l10n)),
          ],
          selected: angle,
          onChanged: onAngle,
          enabled: enabled,
        ),
        AppIconButton(
          icon: AppIcons.reset,
          semanticLabel: l10n.yourBodyResetView,
          style: AppIconButtonStyle.tonal,
          onPressed: onReset,
        ),
      ],
    );
  }
}

/// The body on the page: the cut-out picture or the 3D body, standing on the
/// ground with no card, and the rings over it. The figure takes the stage's
/// height less its inset and is centred; [rings] are drawn on it in the front
/// view only, through the viewer's overlay slot, so they never stand over a
/// skeleton, an error or the empty state.
class MeasureBodyStage extends StatelessWidget {
  const MeasureBodyStage({
    required this.portrait,
    required this.angle,
    required this.resetCount,
    required this.moved,
    required this.onMoved,
    required this.renders,
    required this.rings,
    required this.selected,
    required this.onSelect,
    required this.surfaceBuilder,
    required this.onTryAgain,
    required this.onImageFailed,
    required this.onMeasure,
    this.onAllowPhoto,
    this.allPills = false,
    super.key,
  });

  final MeasurePortraitState portrait;
  final BodyViewAngle angle;
  final int resetCount;

  /// The 3D body was turned by hand: no preset view holds, so no rings.
  final bool moved;
  final VoidCallback onMoved;
  final BodyRenders renders;
  final List<RingEntry> rings;
  final String? selected;
  final ValueChanged<String> onSelect;
  final BodyViewerSurfaceBuilder surfaceBuilder;
  final VoidCallback onTryAgain;
  final VoidCallback onImageFailed;
  final VoidCallback onMeasure;

  /// Asks for the photo consent from the Photo view (after Not Now too).
  final VoidCallback? onAllowPhoto;
  final bool allPills;

  /// The render the Photo view draws for [angle], or null for the front.
  String? _renderFor(BodyViewAngle angle) => switch (angle) {
    BodyViewAngle.front => null,
    BodyViewAngle.side => renders.side,
    BodyViewAngle.back => renders.back,
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final figureHeight = (box.maxHeight - 2 * kMeasureFigureInset).clamp(
          120.0,
          double.infinity,
        );
        final photo = portrait.shownTab == TryOnTab.photo;
        final front = angle == BodyViewAngle.front;
        final render = photo ? _renderFor(angle) : null;
        // The rings ride in the viewer's own overlay slot, so they show only
        // over a drawn picture or a loaded body: never over a skeleton, an
        // error or the empty state.
        // They fill the view they ride on (the 3D stage, or the portrait's
        // card), so a pill stays inside it.
        MeasureRings ringsOverlay({double? figureAspect}) => MeasureRings(
          entries: rings,
          selected: selected,
          onSelect: onSelect,
          allPills: allPills,
          figureAspect: figureAspect,
        );
        final Widget body;
        if (portrait.checking) {
          // The skeleton of the view that will land: the picture's frame or
          // the standing body.
          body = photo
              ? TryOnPhotoBones(height: figureHeight)
              : const Center(child: BodyFigureSkeleton(standing: true));
        } else if (photo) {
          body = TryOnPhotoStage(
            phase: render != null ? TryOnPhotoPhase.ready : portrait.photo,
            renderLimit: portrait.renderLimit,
            imageUrl: render ?? portrait.photoUrl,
            semanticLabel: context.l10n.measurePortraitAlt,
            onTryAgain: onTryAgain,
            onImageFailed: render == null ? onImageFailed : null,
            onAddMeasurements: onMeasure,
            onAllowPhoto: onAllowPhoto,
            height: figureHeight,
            fit: BoxFit.contain,
            cutOut: true,
            overlay: render == null && front ? ringsOverlay() : null,
          );
        } else {
          body = Body3D(
            height: figureHeight,
            angle: angle,
            resetCount: resetCount,
            onMoved: onMoved,
            onMeasure: onMeasure,
            surfaceBuilder: surfaceBuilder,
            overlay: front && !moved
                ? ringsOverlay(figureAspect: kBody3DFigureAspect)
                : null,
          );
        }
        return Center(
          child: SizedBox(height: figureHeight, child: body),
        );
      },
    );
  }
}
