import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_options.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// How tall the 3D stage is on a phone.
const double kTryOnStageHeight = 440;

/// The fabric pills and colour dots the loading layout holds: the app's own
/// presets, which every look without options of its own offers.
const int kTryOnLoadingFabrics = 7;
const int kTryOnLoadingColours = 9;

/// Try On: the shopper's own 3D body wearing the post's 3D garment. They turn
/// and zoom it, switch the fabric and the colour in place, and Order This
/// carries the choice into the request.
///
/// States: loading (a skeleton in the loaded layout), no measurements (on to
/// Measure), fitting (the same layout with "Fitting to your body"), ready,
/// not ready (a plain message, the order still open) and failed (Try Again).
///
/// [onBack], [onOrder] and [onTakeMeasurements] default to the router; tests
/// and the routing owner pass their own. [onOrder] gets the chosen fabric
/// and colour ids.
class TryOnScreen extends ConsumerStatefulWidget {
  const TryOnScreen({
    required this.postId,
    this.onBack,
    this.onOrder,
    this.onTakeMeasurements,
    this.platform,
    this.surfaceBuilder,
    super.key,
  });

  /// The post whose look is tried on.
  final String postId;
  final VoidCallback? onBack;

  /// Order This: on to the order request for the post.
  final void Function(String? fabricId, String? colourId)? onOrder;

  /// The no-measurements state's action: into the capture flow.
  final VoidCallback? onTakeMeasurements;
  final AppPlatform? platform;

  /// The 3D viewer's surface; tests draw a stand-in.
  final TryOnStageSurfaceBuilder? surfaceBuilder;

  @override
  ConsumerState<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends ConsumerState<TryOnScreen> {
  void _back() {
    if (widget.onBack != null) return widget.onBack!();
    if (context.canPop()) {
      context.pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  /// The ids the request carries: the designer's own, or the preset's.
  void _order(TryOnState state) {
    final fabric = (state.fabric?.isAsPictured ?? true)
        ? null
        : state.fabric?.id;
    final colour = state.colour?.isOriginal ?? true ? null : state.colour?.id;
    if (widget.onOrder != null) return widget.onOrder!(fabric, colour);
    whenMeasured(
      context,
      () => unawaited(
        RequestRoute(
          postId: widget.postId,
          fabricId: fabric,
          colourId: colour,
        ).push<void>(context),
      ),
    );
  }

  Future<void> _takeMeasurements() async {
    if (widget.onTakeMeasurements != null) {
      return widget.onTakeMeasurements!();
    }
    await const CaptureRoute().push<void>(context);
    if (mounted) {
      ref.read(tryOnViewModelProvider(widget.postId).notifier).reload();
    }
  }

  /// Pick Skin Tone: the look sheet, closed by the tone once saved; the
  /// picture is asked for again when the sheet closes.
  Future<void> _chooseLook() async {
    await showBodyLookSheet(context, closeOnTone: true);
    if (mounted) _vm.retryPhoto();
  }

  Future<void> _save(TryOnState state) async {
    final saved = await runAction(
      context,
      () => ref
          .read(tryOnRepositoryProvider)
          .saveLook(
            postId: widget.postId,
            fabricId: state.fabric?.offeredByDesigner ?? false
                ? state.fabricId
                : null,
            colourId: state.colour?.offeredByDesigner ?? false
                ? state.colourId
                : null,
          ),
    );
    if (saved && mounted) {
      showAppToast(context, context.l10n.tryOnSaved, kind: ToastKind.success);
    }
  }

  // A no-break space holds the eyebrow and heading lines while loading, so
  // the header is the height it will be once the look arrives.
  Widget _header(BuildContext context, TryOnState state) {
    final l10n = context.l10n;
    final look = state.look;
    final offers =
        state.options?.fabrics.any((f) => f.offeredByDesigner) == true ||
        state.options?.colours.any((c) => c.offeredByDesigner) == true;
    return AppHeader(
      style: AppHeaderStyle.largeTitle,
      title: l10n.tryOnTitle,
      eyebrow: look == null
          ? ' '
          : look.city.isEmpty
          ? l10n.tryOnTitle
          : l10n.tryOnEyebrow(l10n.tryOnTitle, look.city),
      heading: look?.designer ?? ' ',
      subtitle: look?.title ?? ' ',
      subtitleMaxLines: 1,
      onBack: _back,
      backLabel: l10n.bodyBack,
      trailing: state.phase == TryOnPhase.ready && offers
          ? AppHeaderAction(
              label: l10n.tryOnSave,
              onPressed: () => unawaited(_save(state)),
              platform: widget.platform,
            )
          : null,
      platform: widget.platform,
    );
  }

  TryOnViewModel get _vm =>
      ref.read(tryOnViewModelProvider(widget.postId).notifier);

  /// The one-time question about the shopper's own photo, the moment the
  /// server asks for it; closing the sheet is Not Now.
  Future<void> _askConsent() async {
    final allowed = await showTryOnConsentSheet(context);
    if (!mounted) return;
    if (allowed) {
      await _vm.allowPhoto();
    } else {
      await _vm.declinePhoto();
    }
  }

  Future<void> _deletePicture() async {
    if (!await showTryOnDeleteSheet(context) || !mounted) return;
    final deleted = await runAction(context, _vm.deletePicture);
    if (deleted && mounted) {
      showAppToast(
        context,
        context.l10n.tryOnPictureDeleted,
        kind: ToastKind.success,
      );
    }
  }

  /// Photo or 3D, drawn only while the picture is offered.
  Widget _tabs(TryOnState state) => Semantics(
    container: true,
    label: context.l10n.tryOnViewLabel,
    child: AppSegmentedControl<TryOnTab>(
      segments: <(TryOnTab, String)>[
        (TryOnTab.photo, context.l10n.tryOnTabPhoto),
        (TryOnTab.threeD, context.l10n.tryOnTab3d),
      ],
      selected: state.shownTab,
      onChanged: _vm.selectTab,
      platform: widget.platform,
    ),
  );

  /// The picture; on the phone page no taller than leaves its note on the
  /// first screen ([tryOnPhotoRoom]).
  Widget _photoStage(TryOnState state, {double? maxHeight}) => TryOnPhotoStage(
    maxHeight: maxHeight,
    phase: state.photo,
    renderLimit: state.renderLimit,
    imageUrl: state.photoUrl,
    semanticLabel: context.l10n.tryOnPhotoAlt,
    onTryAgain: _vm.retryPhoto,
    onChooseLook: () => unawaited(_chooseLook()),
    onAddMeasurements: () => unawaited(_takeMeasurements()),
    onAllowPhoto: () => unawaited(_askConsent()),
    onImageFailed: _vm.photoImageFailed,
    platform: widget.platform,
  );

  Widget _photoNote(TryOnState state) => TryOnPhotoNote(
    onDelete: state.photo == TryOnPhotoPhase.ready && state.photoUrl != null
        ? () => unawaited(_deletePicture())
        : null,
    platform: widget.platform,
  );

  /// The 3D stage of the ready state, or its skeleton while the look is read
  /// or the garment is fitted.
  Widget _stage(BuildContext context, TryOnState state) {
    final look = state.look;
    if (state.phase != TryOnPhase.ready || look == null) {
      final fitting = state.phase == TryOnPhase.fitting;
      return TryOnStageSkeleton(
        caption: fitting ? context.l10n.tryOnFitting : null,
        note: fitting ? context.l10n.tryOnFitWait : null,
      );
    }
    return TryOnBodyStage(
      glbUrl: state.glbUrl!,
      semanticLabel: look.title,
      surfaceBuilder: widget.surfaceBuilder,
      appearance: TryOnAppearance(
        fabric: state.fabric?.preset,
        colourHex: (state.colour?.isOriginal ?? true)
            ? null
            : state.colour?.hex,
      ),
    );
  }

  Widget _options(TryOnState state) => _FabricAndColour(
    options: state.options!,
    fabricId: state.fabricId,
    colourId: state.colourId,
    onFabric: _vm.chooseFabric,
    onColour: _vm.chooseColour,
  );

  /// Order This is open once the look is read and its 3D (or, on the Photo
  /// view, its picture) is not in the way.
  bool _orderEnabled(TryOnState state) =>
      state.phase == TryOnPhase.ready ||
      state.phase == TryOnPhase.notReady ||
      (state.photoOn &&
          (state.phase == TryOnPhase.fitting ||
              state.phase == TryOnPhase.noMeasurements));

  Widget _orderBar(TryOnState state) => _OrderBar(
    look: state.look!,
    platform: widget.platform,
    onOrder: _orderEnabled(state) ? () => _order(state) : null,
  );

  /// What the 3D view says when there is no 3D body to show: no
  /// measurements, or the fit could not be read.
  Widget? _threeDMessage(BuildContext context, TryOnState state) {
    final l10n = context.l10n;
    return switch (state.phase) {
      TryOnPhase.noMeasurements => EmptyState(
        kind: EmptyStateKind.tryOnBody,
        onCta: () => unawaited(_takeMeasurements()),
      ),
      TryOnPhase.failed => StateMessage.loadFailed(
        context,
        message: state.failure == TryOnFailure.timeout
            ? l10n.tryOnFitTimeoutLine
            : l10n.tryOnErrorLine,
        retryLabel: l10n.tryOnErrorCta,
        onRetry: _vm.reload,
      ),
      _ => null,
    };
  }

  /// The state that stands in place of the stage, its options and the order
  /// bar: no measurements, not ready, or failed. While the picture is
  /// offered, no measurements and a failed fit are the 3D view's own.
  Widget? _message(BuildContext context, TryOnState state) {
    final l10n = context.l10n;
    if (state.phase == TryOnPhase.notReady) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
          AppSpaceTokens.s20,
          0,
        ),
        child: StateMessage(
          kind: StateMessageKind.empty,
          icon: AppIcons.tryOn,
          title: l10n.tryOnNotReadyTitle,
          body: l10n.tryOnNotReadyBody,
        ),
      );
    }
    if (state.photoOn) return null;
    return _threeDMessage(context, state);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tryOnViewModelProvider(widget.postId), (before, after) {
      if (after.photo == TryOnPhotoPhase.consentNeeded &&
          before?.photo != TryOnPhotoPhase.consentNeeded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_askConsent());
        });
      }
    });
    final state = ref.watch(tryOnViewModelProvider(widget.postId));
    final message = _message(context, state);
    final loadedLook = state.look != null;
    if (!context.windowClass.isCompact) {
      return _wide(context, state, message);
    }
    // Order stays open on a look that has no 3D yet: no dead end.
    final showOrder =
        loadedLook &&
        (state.phase == TryOnPhase.notReady ||
            state.phase == TryOnPhase.ready ||
            state.phase == TryOnPhase.fitting ||
            state.photoOn);
    if (state.phase == TryOnPhase.loading) {
      return FitScreenFrame(
        header: _header(context, state),
        bottom: const _OrderBarBones(),
        children: const <Widget>[_TryOnBones()],
      );
    }
    if (message != null) {
      return FitScreenFrame(
        header: _header(context, state),
        bottom: showOrder && state.phase == TryOnPhase.notReady
            ? _orderBar(state)
            : null,
        children: <Widget>[
          if (state.phase == TryOnPhase.noMeasurements) const Spacer(),
          message,
        ],
      );
    }
    final photo = state.shownTab == TryOnTab.photo;
    final threeDMessage = _threeDMessage(context, state);
    final look = state.look!;
    return FitScreenFrame(
      header: _header(context, state),
      bottom: _orderBar(state),
      children: <Widget>[
        if (state.photoOn)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: Center(child: _tabs(state)),
          ),
        if (photo) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s12,
              AppSpaceTokens.s20,
              0,
            ),
            // Read under the frame, where its viewport height is known.
            child: Builder(
              builder: (context) =>
                  _photoStage(state, maxHeight: tryOnPhotoRoom(context)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: _photoNote(state),
          ),
        ] else if (threeDMessage != null)
          threeDMessage
        else
          _StagePad(child: _stage(context, state)),
        if (look.sizeLabel.isNotEmpty || look.sizeNote.isNotEmpty)
          _FitSummary(look: look),
        if (state.readouts.isNotEmpty) _FitList(readouts: state.readouts),
        _options(state),
      ],
    );
  }

  /// The stage of the wide page: the Photo and 3D control over the picture
  /// (with its note) or the 3D view, or the 3D stage alone while the picture
  /// is not offered.
  Widget _wideStage(
    BuildContext context,
    TryOnState state, {
    required bool noteBelow,
  }) {
    if (!state.photoOn) return _stage(context, state);
    final photo = state.shownTab == TryOnTab.photo;
    final threeDMessage = _threeDMessage(context, state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(child: _tabs(state)),
        const SizedBox(height: AppSpaceTokens.s8),
        Expanded(
          child: photo
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(child: _photoStage(state)),
                      if (noteBelow) _photoNote(state),
                    ],
                  ),
                )
              : threeDMessage != null
              ? Center(child: SingleChildScrollView(child: threeDMessage))
              : _stage(context, state),
        ),
      ],
    );
  }

  /// Try On on a medium or expanded window (C84): the header across the
  /// page, the stage beside the controls in landscape and above them in
  /// portrait; the message states sit centred under the header.
  Widget _wide(BuildContext context, TryOnState state, Widget? message) {
    final ios = AppPlatform.resolve(context, widget.platform).isIos;
    // In landscape the note and the delete action sit in the pane beside the
    // picture, so the picture takes the whole height; in portrait they sit
    // under it.
    final landscape = AdaptiveMetrics.isLandscape(context.windowSize);
    if (state.phase == TryOnPhase.loading) {
      return _WideTryOnFrame(
        header: _header(context, state),
        ios: ios,
        stage: _PhotoLoadingStage(noteBelow: !landscape),
        details: const <Widget>[_TryOnBones(optionsOnly: true)],
        bottom: const _OrderBarBones(),
      );
    }
    if (message != null) {
      return _WideTryOnFrame(
        header: _header(context, state),
        ios: ios,
        state: message,
        bottom: state.phase == TryOnPhase.notReady ? _orderBar(state) : null,
      );
    }
    final look = state.look!;
    return _WideTryOnFrame(
      header: _header(context, state),
      ios: ios,
      stage: _wideStage(context, state, noteBelow: !landscape),
      details: <Widget>[
        if (look.sizeLabel.isNotEmpty || look.sizeNote.isNotEmpty)
          _FitSummary(look: look, hug: true),
        _options(state),
      ],
      paneExtra: <Widget>[
        if (state.readouts.isNotEmpty) _FitTable(readouts: state.readouts),
        if (landscape && state.shownTab == TryOnTab.photo)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: _photoNote(state),
          ),
      ],
      bottom: _orderBar(state),
    );
  }
}

/// The loading stage of the wide page: the Photo and 3D control and the
/// picture's frame, in the places the loaded stage puts them.
class _PhotoLoadingStage extends StatelessWidget {
  const _PhotoLoadingStage({required this.noteBelow});

  final bool noteBelow;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const Center(child: _TabsBone()),
      const SizedBox(height: AppSpaceTokens.s8),
      Expanded(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Flexible(child: TryOnPhotoBones()),
              if (noteBelow) const TryOnPhotoNoteBones(),
            ],
          ),
        ),
      ),
    ],
  );
}

/// The loading Photo and 3D control.
class _TabsBone extends StatelessWidget {
  const _TabsBone();

  @override
  Widget build(BuildContext context) =>
      const FitBone(width: 132, height: 44, radius: 100);
}

/// The 20 px sides and the 12 px above the stage of the phone page.
class _StagePad extends StatelessWidget {
  const _StagePad({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpaceTokens.s20,
      AppSpaceTokens.s12,
      AppSpaceTokens.s20,
      0,
    ),
    child: SizedBox(height: kTryOnStageHeight, child: child),
  );
}

/// The loading stage and the fitting stage: the stage card with the body
/// figure block where the model will be, and [caption] under it while the
/// garment is fitted, with [note] saying how long that takes and that the
/// shopper may leave (the server tells them when the fit is ready).
class TryOnStageSkeleton extends StatelessWidget {
  const TryOnStageSkeleton({this.caption, this.note, super.key});

  final String? caption;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return TryOnStageCard(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const BodyFigureSkeleton(),
          if (caption != null || note != null)
            Positioned(
              left: AppSpaceTokens.s16,
              right: AppSpaceTokens.s16,
              bottom: AppSpaceTokens.s16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (caption != null)
                    Text(
                      caption!,
                      textAlign: TextAlign.center,
                      style: type.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  if (note != null)
                    Padding(
                      padding: EdgeInsets.only(
                        top: caption == null ? 0 : AppSpaceTokens.s4,
                      ),
                      child: Text(
                        note!,
                        key: const Key('try-on-fit-wait'),
                        textAlign: TextAlign.center,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The page of Try On on a medium or expanded window: [header] across the
/// top, then the [stage] beside the [details] and [bottom] (landscape) or
/// above them (portrait), or a [state] centred in place of all three. The
/// [bottom] order row ends the content.
class _WideTryOnFrame extends StatelessWidget {
  const _WideTryOnFrame({
    required this.header,
    required this.ios,
    this.stage,
    this.details = const <Widget>[],
    this.paneExtra = const <Widget>[],
    this.bottom,
    this.state,
  });

  final Widget header;
  final bool ios;
  final Widget? stage;
  final List<Widget> details;

  /// Drawn after [details] in the landscape pane only, in its own card.
  final List<Widget> paneExtra;
  final Widget? bottom;
  final Widget? state;

  /// The order row's width.
  static const double _orderWidth = 480;

  /// The most the stage grows in portrait.
  static const double _portraitStageMax = 720;

  /// The pane beside the stage in landscape: 36% of the width, 460 to 500,
  /// so the order bar keeps its price and button on one line at large text
  /// and the stage takes the rest.
  static double _paneWidth(double windowWidth) =>
      (windowWidth * 0.36).clamp(460.0, 500.0).roundToDouble();

  /// A group of the landscape pane on the surface card, its height its
  /// content's.
  static Widget _card(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
    child: AppSurface(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(child: Builder(builder: _content)),
    );
  }

  Widget _content(BuildContext context) {
    final window = context.windowSize;
    final margin = AdaptiveMetrics.pageMargin(window.width);
    // The phone parts keep their own 20 px sides.
    final inset = margin - AppSpaceTokens.s20;
    final top = Padding(
      padding: EdgeInsets.symmetric(horizontal: margin - AppSpaceTokens.s16),
      child: header,
    );
    // The order row ends the content, never pinned.
    final bar = bottom;
    final order = bar == null
        ? null
        : AppEndAction(maxWidth: _orderWidth, child: bar);
    if (state != null) {
      return AdaptiveStateArea(
        header: top,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[?state, ?order],
          ),
        ),
      );
    }
    final landscape = AdaptiveMetrics.isLandscape(window);
    final stageBox = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: landscape ? double.infinity : _portraitStageMax,
        ),
        child: stage,
      ),
    );
    final options = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: details,
    );
    if (landscape) {
      // The stage fills the height at the left; the pane beside it reads
      // from the top: the options and the fit read on their cards, the
      // order row ends them.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          top,
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(margin, 0, inset, 0),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
                      child: stageBox,
                    ),
                  ),
                  const SizedBox(width: AppSpaceTokens.s20),
                  SizedBox(
                    width: _paneWidth(window.width),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(
                        top: AppSpaceTokens.s8,
                        bottom: AppSpaceTokens.s24,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _card(details),
                          if (paneExtra.isNotEmpty) ...<Widget>[
                            const SizedBox(height: AppSpaceTokens.s24),
                            _card(paneExtra),
                          ],
                          ?order,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    // Portrait: the stage across the page, as large as the room left by
    // the options and the order row under it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        top,
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s8,
              margin,
              AppSpaceTokens.s8,
            ),
            child: stageBox,
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: options,
        ),
        ?order,
        const SizedBox(height: AppSpaceTokens.s8),
      ],
    );
  }
}

String _regionLabel(BuildContext context, BodyRegion region) {
  final l10n = context.l10n;
  return switch (region) {
    BodyRegion.bust => l10n.yourBodyBust,
    BodyRegion.chest => l10n.yourBodyChest,
    BodyRegion.waist => l10n.yourBodyWaist,
    BodyRegion.hips => l10n.yourBodyHips,
  };
}

/// The fit read without a draped render: one read-out per region, the same
/// read-out the stage's callouts use.
class _FitList extends StatelessWidget {
  const _FitList({required this.readouts});

  final List<TryOnReadout> readouts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          for (final readout in readouts)
            Builder(
              builder: (context) {
                final region = _regionLabel(context, readout.region);
                final tight = readout.fit == FitVerdict.tight;
                return AppFitReadout(
                  title: tight ? l10n.tryOnTightAt(region) : l10n.tryOnFitsYou,
                  detail: l10n.tryOnRegionDetail(
                    region,
                    formatCm(readout.bodyCm),
                  ),
                  fit: tight ? AppFit.tight : AppFit.fits,
                  wrap: true,
                );
              },
            ),
        ],
      ),
    );
  }
}

/// The fit read-outs as a list beside the stage on an iPad in landscape, on
/// its card: each region with the customer's measurement (the measurement
/// figure style) and whether the look fits it.
class _FitTable extends StatelessWidget {
  const _FitTable({required this.readouts});

  final List<TryOnReadout> readouts;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              l10n.tryOnYourFit,
              style: type.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          for (final (index, readout) in readouts.indexed) ...<Widget>[
            if (index > 0) const AppDivider(),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _rowHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpaceTokens.s12,
                ),
                child: Row(
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AppStat(
                          label: _regionLabel(context, readout.region),
                          value: formatCm(readout.bodyCm),
                        ),
                      ),
                    ),
                    Flexible(
                      child: AppBadge(
                        label: readout.fit == FitVerdict.tight
                            ? l10n.tryOnTightAt(
                                _regionLabel(context, readout.region),
                              )
                            : l10n.tryOnFitsYou,
                        kind: readout.fit == FitVerdict.tight
                            ? AppBadgeKind.tight
                            : AppBadgeKind.fitsYou,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// One region's row: its name over the measurement figure.
  static const double _rowHeight = 72;
}

/// Figma `Fit Summary` (29:612): the size and the made-to-measure note. The
/// size is a read-only pill; the shared chip has no read-only form.
class _FitSummary extends StatelessWidget {
  const _FitSummary({required this.look, this.hug = false});

  final TryOnLook look;

  /// The pill hugs its label (the iPad page), instead of taking its share
  /// of the row.
  final bool hug;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        children: <Widget>[
          if (look.sizeLabel.isNotEmpty) ...<Widget>[
            Flexible(
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s12,
                ),
                alignment: hug ? null : Alignment.center,
                decoration: BoxDecoration(
                  color: colors.bgSurface,
                  border: Border.all(color: colors.lineStrong),
                  borderRadius: BorderRadius.circular(radii.full),
                ),
                child: Center(
                  widthFactor: hug ? 1 : null,
                  child: Text(
                    look.sizeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.label.copyWith(color: colors.textPrimary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
          ],
          Expanded(
            // The whole note at any text size: it wraps, never cut short.
            child: Text(
              look.sizeNote,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma `Order Bar` (29:638): lead time and price beside the order button.
class _OrderBar extends StatelessWidget {
  const _OrderBar({
    required this.look,
    required this.platform,
    required this.onOrder,
  });

  final TryOnLook look;
  final AppPlatform? platform;
  final VoidCallback? onOrder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final l10n = context.l10n;
    // The bar is the window's width (at most 480) less the 20 px sides, read
    // from the window, not measured: it sits in a sliver that asks for its
    // intrinsic height.
    final barWidth =
        math.min(context.windowSize.width, FitScreenFrame.wideBarWidth) -
        2 * AppSpaceTokens.s20;
    // The lead time and price take at most half the bar, so a large text
    // scale ellipsises them before it pushes the order button out; the bar
    // grows with them past its 48 minimum.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppLayoutTokens.touchTarget),
      child: Builder(
        builder: (context) => Row(
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (barWidth - AppSpaceTokens.s16) / 2,
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpaceTokens.s12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (look.leadDays > 0)
                      Text(
                        l10n.tryOnReadyIn(look.leadDays),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    if ((look.priceCents, look.currency) case (
                      final int cents,
                      final String currency,
                    ))
                      // A price is never cut: past its room it scales down.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          formatMoney(cents, currency: currency),
                          maxLines: 1,
                          style: typography.heading.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s16),
            Expanded(
              child: Button(
                label: l10n.tryOnOrder,
                expand: true,
                onPressed: onOrder,
                platform: platform,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Figma `Fabric and Colour` (29:619): a fabric pill row and a colour dot
/// row with the chosen colour's name. The garment changes in the viewer as
/// each is chosen.
class _FabricAndColour extends StatelessWidget {
  const _FabricAndColour({
    required this.options,
    required this.fabricId,
    required this.colourId,
    required this.onFabric,
    required this.onColour,
  });

  final TryOnOptions options;
  final String? fabricId;
  final String? colourId;
  final ValueChanged<String> onFabric;
  final ValueChanged<String> onColour;

  /// The row label's width, wide enough for Colour at Android's type.
  static const double _labelWidth = 56;

  /// Centres the label on the 44 px swatch slot.
  static const double _labelInset = 11;

  Widget _row(
    BuildContext context, {
    required String label,
    required double spacing,
    required List<Widget> items,
  }) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: _labelWidth,
          child: Padding(
            padding: const EdgeInsets.only(top: _labelInset),
            // Wraps under a large text size rather than being cut off.
            child: Text(
              label,
              style: typography.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          ),
        ),
        const SizedBox(width: AppSpaceTokens.s10),
        Expanded(
          child: Wrap(
            spacing: spacing,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: items,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final l10n = context.l10n;
    final chosen = options.colour(colourId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _row(
            context,
            label: l10n.tryOnFabric,
            spacing: AppSpaceTokens.s8,
            items: <Widget>[
              for (final fabric in options.fabrics)
                AppSwatch.fabric(
                  label: fabric.isAsPictured
                      ? l10n.tryOnFabricAsPictured
                      : fabric.name,
                  selected: fabric.id == fabricId,
                  onPressed: () => onFabric(fabric.id),
                ),
            ],
          ),
          _row(
            context,
            label: l10n.tryOnColour,
            spacing: 0,
            items: <Widget>[
              for (final colour in options.colours)
                AppSwatch.colour(
                  color: ColourPreset(
                    id: colour.id,
                    name: colour.name,
                    hex: colour.hex,
                  ).color,
                  semanticLabel: colour.name,
                  selected: colour.id == colourId,
                  onPressed: () => onColour(colour.id),
                ),
              if (chosen != null)
                Text(
                  chosen.name,
                  style: typography.body.copyWith(color: colors.textSecondary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The loading layout: the stage card, the fit summary and the two option
/// rows, in the places the loaded screen puts them.
class _TryOnBones extends StatelessWidget {
  const _TryOnBones({this.optionsOnly = false});

  /// Only the fit summary and the option rows (the wide page draws the stage
  /// apart from them).
  final bool optionsOnly;

  @override
  Widget build(BuildContext context) {
    final options = <Widget>[
      const Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          0,
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            FitBone(width: 147, height: 28, radius: 100),
            Expanded(child: FitBone(height: 12, radius: 4)),
          ],
        ),
      ),
      const _OptionRowBones(
        label: _FabricAndColour._labelWidth,
        count: kTryOnLoadingFabrics,
        top: AppSpaceTokens.s12,
        spacing: AppSpaceTokens.s8,
        item: FitBone(width: 88, height: 28, radius: 100),
      ),
      const _OptionRowBones(
        label: _FabricAndColour._labelWidth,
        count: kTryOnLoadingColours,
        top: 0,
        spacing: 0,
        slotWidth: AppIconButton.touchTarget,
        item: FitBone(width: 32, height: 32, radius: 100),
      ),
    ];
    if (optionsOnly) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: options,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: AppSpaceTokens.s12),
          child: Center(child: _TabsBone()),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
            AppSpaceTokens.s20,
            0,
          ),
          child: Builder(
            builder: (context) =>
                TryOnPhotoBones(maxHeight: tryOnPhotoRoom(context)),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: TryOnPhotoNoteBones(),
        ),
        ...options,
      ],
    );
  }
}

/// One fabric or colour row of the loading layout: the label line and its
/// swatches, wrapping as the loaded row does.
class _OptionRowBones extends StatelessWidget {
  const _OptionRowBones({
    required this.label,
    required this.count,
    required this.item,
    required this.top,
    required this.spacing,
    this.slotWidth,
  });

  final double label;
  final int count;
  final Widget item;
  final double top;
  final double spacing;

  /// The slot's width where it is not the item's own.
  final double? slotWidth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        top,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: _FabricAndColour._labelInset),
            child: FitBone(width: label, height: 12, radius: 4),
          ),
          const SizedBox(width: AppSpaceTokens.s10),
          Expanded(
            child: Wrap(
              spacing: spacing,
              children: <Widget>[
                for (var i = 0; i < count; i++)
                  SizedBox(
                    width: slotWidth,
                    height: AppIconButton.touchTarget,
                    child: Center(widthFactor: 1, child: item),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The loading order bar: lead time, price and the order button.
class _OrderBarBones extends StatelessWidget {
  const _OrderBarBones();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: Row(
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          Padding(
            padding: EdgeInsetsDirectional.only(start: AppSpaceTokens.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                FitBone(width: 92, height: 12, radius: 4),
                FitBone(width: 84, height: 16, radius: 4),
              ],
            ),
          ),
          Expanded(child: FitBone(height: 48, radius: 12)),
        ],
      ),
    );
  }
}
