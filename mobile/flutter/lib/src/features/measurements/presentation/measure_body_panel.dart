import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show TryOnPhotoPhase, TryOnTab;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The room the Measure tab leaves the body between its header and the
/// pulled-up measurements sheet; the body fills it instead of a fixed
/// width-based stage.
class MeasureStage extends InheritedWidget {
  const MeasureStage({required this.height, required super.child, super.key});

  final double height;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MeasureStage>()?.height;

  @override
  bool updateShouldNotify(MeasureStage oldWidget) => height != oldWidget.height;
}

/// The Measure tab's body panel: the photo-realistic portrait of the person
/// first (made from their own front capture photo, in fitted base clothing),
/// and the 3D body, to turn and fit, one tap away. The Photo and 3D control
/// shows only while the portrait is offered; otherwise the panel is the 3D
/// body alone, as it was.
///
/// The portrait is drawn in the rectangle of the 3D stage ([heightOf] the
/// column width), so its "Rendering…" skeleton, the picture and the 3D
/// stage are one box. [threeD] is the unchanged 3D body widget.
class MeasureBodyPanel extends ConsumerStatefulWidget {
  const MeasureBodyPanel({
    required this.threeD,
    required this.heightOf,
    super.key,
  });

  final Widget threeD;
  final double Function(double width) heightOf;

  @override
  ConsumerState<MeasureBodyPanel> createState() => _MeasureBodyPanelState();
}

class _MeasureBodyPanelState extends ConsumerState<MeasureBodyPanel> {
  MeasurePortraitViewModel get _vm =>
      ref.read(measurePortraitViewModelProvider.notifier);

  Future<void> _askConsent() async {
    final allowed = await showTryOnConsentSheet(context, portrait: true);
    if (!mounted) return;
    if (allowed) {
      await _vm.allow();
    } else {
      await _vm.decline();
    }
  }

  Future<void> _delete() async {
    if (!await showTryOnDeleteSheet(context, portrait: true) || !mounted) {
      return;
    }
    final deleted = await runAction(context, _vm.deletePortrait);
    if (deleted && mounted) {
      showAppToast(
        context,
        context.l10n.tryOnPictureDeleted,
        kind: ToastKind.success,
      );
    }
  }

  Widget _tabs(MeasurePortraitState state) => Semantics(
    container: true,
    label: context.l10n.measurePortraitViewLabel,
    child: AppSegmentedControl<TryOnTab>(
      segments: <(TryOnTab, String)>[
        (TryOnTab.photo, context.l10n.tryOnTabPhoto),
        (TryOnTab.threeD, context.l10n.tryOnTab3d),
      ],
      selected: state.shownTab,
      onChanged: _vm.selectTab,
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(vaultViewModelProvider, (_, _) => _vm.refresh())
      ..listen(measurePortraitViewModelProvider, (before, after) {
        if (after.photo == TryOnPhotoPhase.consentNeeded &&
            before?.photo != TryOnPhotoPhase.consentNeeded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_askConsent());
          });
        }
      });
    final state = ref.watch(measurePortraitViewModelProvider);
    if (!state.photoOn) return widget.threeD;
    return LayoutBuilder(
      builder: (context, box) {
        final height =
            MeasureStage.maybeOf(context) ?? widget.heightOf(box.maxWidth);
        final photo = state.shownTab == TryOnTab.photo;
        return Padding(
          padding: const EdgeInsets.only(top: AppLayoutTokens.itemGap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(child: state.checking ? const _TabsBone() : _tabs(state)),
              const SizedBox(height: AppLayoutTokens.itemGap),
              if (state.checking)
                TryOnPhotoBones(height: height)
              else if (photo)
                TryOnPhotoStage(
                  phase: state.photo,
                  imageUrl: state.photoUrl,
                  semanticLabel: context.l10n.measurePortraitAlt,
                  onTryAgain: _vm.retry,
                  onImageFailed: _vm.imageFailed,
                  height: height,
                  fit: BoxFit.contain,
                  cutOut: true,
                )
              else
                widget.threeD,
              if (state.checking)
                const TryOnPhotoNoteBones()
              else if (photo)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppLayoutTokens.pageMargin,
                  ),
                  child: TryOnPhotoNote(
                    onDelete:
                        state.photo == TryOnPhotoPhase.ready &&
                            state.photoUrl != null
                        ? () => unawaited(_delete())
                        : null,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The loading Photo and 3D control.
class _TabsBone extends StatelessWidget {
  const _TabsBone();

  @override
  Widget build(BuildContext context) =>
      const FitBone(width: 132, height: 44, radius: 100);
}
