import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:apparule/src/core/app_settings.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/capture_results_signal.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/capture_outline_paths.dart'
    show CaptureBody;
import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/processing_constellation.dart';
import 'package:apparule/src/core/ui/progress.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/tip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/weight_field.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/capture_sample_catalog_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/capture_state_page.dart';
import 'package:apparule/src/features/measurements/presentation/capture_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/height_suspect_note.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/measurements/presentation/measurement_edit_sheet.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/features/measurements/presentation/photo_check_screen.dart';
import 'package:apparule/src/features/measurements/presentation/weight_accuracy_note.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_page.dart';
import 'package:apparule/src/features/profile/data/body_choice_provider.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// C6 — measurement capture (mobile-implementation.md §10; pages.md C6;
/// M-10 two-pose), in the Figma `Capture · Front` / `Capture · Checking` /
/// `Measurements` frames: front viewfinder "Step 1 of 2 · Front Photo" →
/// side viewfinder and height step when not on file (still Step 1 of 2, the
/// capture) → processing → Photo Check "Step 2 of 2 · Quality Check" on a
/// failure or the measurements list on success. The camera
/// permission dead end and the MI-13 manual fallback stay.
class CaptureScreen extends ConsumerWidget {
  const CaptureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final state = ref.watch(captureViewModelProvider);
    final viewModel = ref.read(captureViewModelProvider.notifier);
    // A designer capturing for a client: the steps name the client (R21).
    final clientName = ref.watch(clientTargetProvider)?.firstName;

    ref.listen(captureViewModelProvider, (previous, next) {
      if (next.saved && previous?.saved != true) {
        // Save landed → the vault lists it (C7).
        goAfterSave(context, ref);
      }
      if (next.step == CaptureStep.qcFail &&
          previous?.step != CaptureStep.qcFail) {
        // MI-20: error buzz on capture failed.
        AppHaptics.error();
      }
      // Announce the 3-2-1 arming and the capture firing; the ring's live
      // region carries the per-tick counts in between.
      final wasCounting = previous?.countdown != null;
      if (next.countdown != null && !wasCounting) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            l10n.captureCountdownA11y,
            Directionality.of(context),
          ),
        );
      }
      if (wasCounting && next.countdown == null) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            l10n.captureCapturedA11y,
            Directionality.of(context),
          ),
        );
      }
      if (next.tooDark && !previous!.tooDark) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            l10n.measureLightTooDark,
            Directionality.of(context),
          ),
        );
      }
      // The pose advance (front → side) — the step caption swaps; announce
      // it for everyone else.
      if (previous?.pose == CapturePose.front &&
          next.pose == CapturePose.side &&
          next.step == CaptureStep.camera) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            clientName == null
                ? l10n.capturePoseSideA11y
                : l10n.clientCapturePoseSideA11y(clientName),
            Directionality.of(context),
          ),
        );
      }
    });

    final camera = ref.watch(cameraServiceProvider);
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        const HomeRoute().go(context);
      }
    }

    Future<void> help() async {
      viewModel.pauseCapture();
      await const CaptureGuideRoute().push<void>(context);
      if (context.mounted) viewModel.resumeCapture();
    }

    final framed = !context.windowClass.isCompact;
    final results = state.step == CaptureStep.results;
    final content = switch (state.step) {
      CaptureStep.camera => _CameraStep(
        state: state,
        camera: camera,
        viewModel: viewModel,
        onBack: back,
        onHelp: help,
        clientName: clientName,
      ),
      CaptureStep.height => _HeightStep(
        state: state,
        viewModel: viewModel,
        onBack: back,
        clientName: clientName,
      ),
      CaptureStep.processing => _ProcessingStep(
        state: state,
        clientName: clientName,
      ),
      CaptureStep.qcFail => _QcFailStep(
        state: state,
        viewModel: viewModel,
        onBack: back,
        onHelp: help,
        clientName: clientName,
      ),
      CaptureStep.results => _ResultsStep(
        clientName: clientName,
        state: state,
        viewModel: viewModel,
        onBack: back,
        onHelp: help,
      ),
      CaptureStep.unavailable => _UnavailableStep(
        state: state,
        viewModel: viewModel,
        onBack: back,
        clientName: clientName,
      ),
      CaptureStep.permission when framed => AdaptiveMediaPage(
        ground: colors.bgGround,
        topRow: Row(
          children: <Widget>[
            AppIconButton(
              icon: AppIcons.chevronLeft,
              style: AppIconButtonStyle.bare,
              semanticLabel: l10n.captureBack,
              onPressed: back,
            ),
          ],
        ),
        mediaBuilder: (context, _) => Image(
          image: AssetImage(OnboardingPage.body.imageAsset),
          fit: BoxFit.cover,
          alignment: OnboardingPage.body.imageAlignment,
          excludeFromSemantics: true,
        ),
        copyBuilder: (context, _) {
          const kind = EmptyStateKind.cameraPermission;
          final type = context.appType;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  kind.icon,
                  size: AppIconTokens.md,
                  color: colors.accentDefault,
                ),
              ),
              const SizedBox(height: AppSpaceTokens.s4),
              Text(
                kind.title(context.l10n),
                style: type.display.copyWith(color: colors.textPrimary),
              ),
              Text(
                kind.body(context.l10n),
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ],
          );
        },
        actions: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Button(
              label: EmptyStateKind.cameraPermission.cta(context.l10n)!,
              expand: true,
              onPressed: _openSystemSettings,
            ),
            Button(
              label: EmptyStateKind.cameraPermission.secondaryCta(
                context.l10n,
              )!,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () => _enterManually(context, viewModel),
            ),
          ],
        ),
      ),
      CaptureStep.permission => Column(
        children: <Widget>[
          AppHeader(
            title: l10n.captureHeaderTitle,
            onBack: back,
            backLabel: l10n.captureBack,
          ),
          Expanded(
            child: EmptyStateBody(
              kind: EmptyStateKind.cameraPermission,
              onCta: _openSystemSettings,
              onSecondaryCta: () => _enterManually(context, viewModel),
            ),
          ),
        ],
      ),
    };
    // C84: every step lays itself out across the window; the measurements
    // keep the page margin beside the rail.
    final margin = AdaptiveMetrics.pageMargin(context.windowSize.width);
    // Expanded windows put the measurements in split panes, which keep the
    // margins themselves.
    final framedResults = framed && results && !context.windowClass.isExpanded
        ? Padding(
            // The list rows carry their own 20 sides.
            padding: EdgeInsets.symmetric(
              horizontal: margin - AppSpaceTokens.s20,
            ),
            child: content,
          )
        : content;
    // The whole-screen pages (height, measuring, camera access) reach the
    // window's edges and keep clear of its bars themselves.
    final ownSafeArea =
        framed &&
        (state.step == CaptureStep.height ||
            state.step == CaptureStep.processing ||
            state.step == CaptureStep.permission ||
            state.step == CaptureStep.unavailable);
    final scaffold = Scaffold(
      backgroundColor: results ? context.pageGround : colors.bgGround,
      body: ownSafeArea ? framedResults : SafeArea(child: framedResults),
    );
    if (!results) return scaffold;
    // The measurements are a page of the You tab on an iPad: the rail
    // beside them and, in landscape, the 3D body beside the list.
    final body = framed && context.windowClass.isExpanded
        ? _pendingBody(state)
        : null;
    return _ResultsSignal(
      child: body == null
          ? scaffold
          : SplitPanes(
              // The 3D body takes its share of the window (C84), its stage
              // drawn at the pane's size, not the phone card's.
              primaryWidth: (width) =>
                  (width * 0.42).clamp(429.0, 560.0).roundToDouble(),
              divider: false,
              primary: YourBodyScreen(
                profile: body,
                showTryLooks: false,
                // One back in the window: the measurements' own.
                showBack: false,
                // No 3D view of an unsaved scan yet: the two photos it is
                // built from fill the pane under the read-outs.
                photos: <({ImageProvider<Object> image, String label})>[
                  if (state.frontPhoto case final front?)
                    (
                      image: MemoryImage(front.bytes),
                      label: context.l10n.photoCheckFrontPhoto,
                    ),
                  if (state.sidePhoto case final side?)
                    (
                      image: MemoryImage(side.bytes),
                      label: context.l10n.photoCheckSidePhoto,
                    ),
                ],
                onBack: back,
                onRetake: viewModel.retakeSession,
              ),
              secondary: scaffold,
            ),
    );
  }

  /// The body the pending scan builds, for the landscape 3D pane.
  static BodyProfile? _pendingBody(CaptureState state) {
    final session = state.session;
    if (session == null) return null;
    return bodyFromSessions(<BodySource>[
      (
        method: session.method,
        heightCm: state.heightCm ?? session.inputHeightCm,
        measurementsCm: <String, double>{
          for (final measurement in session.measurements)
            measurement.name: measurement.valueCm,
        },
      ),
    ]);
  }

  /// Settings deep-link (flows/vault.md §1 camera-permission edge case).
  static Future<void> _openSystemSettings() => openAppSettings();
}

/// Tape entry instead of the photos: the capture's draft goes with it, then
/// manual entry replaces the capture.
void _enterManually(BuildContext context, CaptureViewModel viewModel) {
  unawaited(viewModel.abandonForManualEntry());
  const ManualEntryRoute().pushReplacement(context);
}

/// Tells the adaptive frame the measurements are on screen, for as long as
/// this is mounted.
class _ResultsSignal extends ConsumerStatefulWidget {
  const _ResultsSignal({required this.child});

  final Widget child;

  @override
  ConsumerState<_ResultsSignal> createState() => _ResultsSignalState();
}

class _ResultsSignalState extends ConsumerState<_ResultsSignal> {
  late final ValueNotifier<bool> _shown = ref.read(captureResultsProvider);

  @override
  void initState() {
    super.initState();
    _shown.value = true;
  }

  @override
  void dispose() {
    _shown.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The flip control: a 44 pt round media chip (the fill the mode strip and
/// hints use over the camera) so the glyph reads on light and dark previews.
class _FlipChip extends StatelessWidget {
  const _FlipChip({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox.square(
      dimension: 44,
      child: AppTapArea(
        onPressed: onPressed,
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: label,
        builder: (context, state) => SizedBox.square(
          dimension: 44,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.mediaPill,
              shape: BoxShape.circle,
            ),
            child: Icon(
              AppIcons.flip,
              size: AppIconTokens.md,
              color: colors.textOnMedia,
            ),
          ),
        ),
      ),
    );
  }
}

/// Viewfinder step (Figma `Capture · Front`, 27:291 and 37:439): inline
/// header with Help, the step indicator, the camera card with the Capture
/// Kit outline and guide pill, four numbered tips and the capture controls
/// (Your Height, shutter, Timer chip). The 3-2-1 still arms by itself after
/// the searching beat while the Timer chip is on; the shutter captures at
/// once.
class _CameraStep extends StatelessWidget {
  const _CameraStep({
    required this.state,
    required this.camera,
    required this.viewModel,
    required this.onBack,
    required this.onHelp,
    this.clientName,
  });

  final CaptureState state;
  final CameraService camera;
  final CaptureViewModel viewModel;
  final VoidCallback onBack;
  final VoidCallback onHelp;
  final String? clientName;

  /// The shortest the screen draws before it scrolls: the chrome of Figma's
  /// frame around a 260 px camera card (iOS, Android).
  static const double _minHeightIos = 566;
  static const double _minHeightAndroid = 590;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final ios = AppPlatform.resolve(context).isIos;
    final side = state.pose == CapturePose.side;
    final counting = state.countdown != null;
    final dev = camera is CameraServiceFake ? const _DevScenarioAction() : null;

    final header = AppHeader(
      title: l10n.captureHeaderTitle,
      onBack: onBack,
      backLabel: l10n.captureBack,
      trailing: AppHeaderAction(label: l10n.captureHelp, onPressed: onHelp),
    );
    final stepIndicator = AppStepIndicator(
      step: 1,
      label: side ? l10n.captureStepSide : l10n.captureStepFront,
    );
    // The dev QC selector sits on the card corner: the header's iOS action
    // slot is 80 px, too small for it and Help.
    final preview = Stack(
      children: <Widget>[
        Positioned.fill(
          // The guide traces the body the person chose; the sample camera
          // serves that body's photo, so the two always match.
          child: Consumer(
            builder: (context, ref, _) {
              final choice =
                  ref.watch(bodyChoiceProvider).value ?? BodyChoice.neutral;
              final fake = camera;
              if (fake is CameraServiceFake) fake.body = choice;
              return CaptureOverlay(
                card: true,
                pose: state.pose,
                body: switch (choice) {
                  BodyChoice.women => CaptureBody.women,
                  BodyChoice.men => CaptureBody.men,
                  BodyChoice.neutral => CaptureBody.neutral,
                },
                tooDark: state.tooDark,
                guide: counting
                    ? CaptureGuide.countdown
                    : state.cameraReady
                    ? CaptureGuide.ready
                    : CaptureGuide.searching,
                countdown: state.countdown ?? CountdownCount.three,
                child: state.cameraReady
                    ? camera.buildPreview(pose: state.pose)
                    : null,
              );
            },
          ),
        ),
        if (dev != null)
          PositionedDirectional(
            top: AppSpaceTokens.s4,
            end: AppSpaceTokens.s4,
            child: dev,
          ),
        if (state.canFlip)
          // Centred on the Ready chip's centre line (16 up, 24 high) and 8
          // clear of the corner mark's arm (14 in, 24 long).
          PositionedDirectional(
            bottom: 6,
            end: 46,
            child: _FlipChip(
              label: state.facing == CameraFacing.back
                  ? l10n.captureFlipToFront
                  : l10n.captureFlipToBack,
              onPressed: counting
                  ? null
                  : () => unawaited(viewModel.flipCamera()),
            ),
          ),
      ],
    );
    final heightField = Consumer(
      builder: (context, ref, _) => HeightReadout(
        unit: ref.watch(heightUnitControllerProvider),
        heightCm: state.heightCm,
        radius: radii.md,
        onPressed: () => _editHeight(context),
        label: clientName == null
            ? l10n.captureHeightLabel
            : l10n.clientCaptureHeightLabel(clientName!),
      ),
    );
    final shutter = AppShutterButton(
      semanticLabel: state.tooDark
          ? l10n.captureShutterDarkA11y
          : l10n.captureShutterLabel,
      onMedia: true,
      onPressed: state.cameraReady && !state.tooDark
          ? () => unawaited(viewModel.captureNow())
          : null,
    );
    final timer = AppChip(
      label: l10n.captureTimerChip,
      selected: state.autoTimer,
      unfilled: true,
      onPressed: viewModel.toggleAutoTimer,
    );
    final tips = <Widget>[
      AppTip(number: '1', text: l10n.captureTip1),
      AppTip(
        number: '2',
        text: !side
            ? l10n.captureTip2
            : clientName == null
            ? l10n.captureTip2Side
            : l10n.clientCaptureTip2Side,
      ),
      AppTip(number: '3', text: l10n.captureTip3),
      AppTip(number: '4', text: l10n.captureTip4),
    ];
    final windowClass = context.windowClass;

    if (!windowClass.isCompact) {
      return _wide(
        context,
        header: header,
        stepIndicator: stepIndicator,
        preview: preview,
        tips: tips,
        heightField: heightField,
        shutter: shutter,
        timer: timer,
      );
    }

    final bodyChildren = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s4,
          AppSpaceTokens.s20,
          0,
        ),
        child: stepIndicator,
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
            AppSpaceTokens.s20,
            0,
          ),
          child: preview,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s14,
          AppSpaceTokens.s20,
          0,
        ),
        child: Column(
          spacing: AppSpaceTokens.s10,
          children: <Widget>[
            Container(height: 1, color: colors.lineHairline),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Expanded(child: tips[0]),
                Expanded(child: tips[1]),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Expanded(child: tips[2]),
                Expanded(child: tips[3]),
              ],
            ),
          ],
        ),
      ),
      // Figma's flexible spacer: 47 px on iOS, 62 px on Android.
      SizedBox(height: ios ? 47 : 62),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s20,
          vertical: AppSpaceTokens.s8,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            SizedBox(width: 128, child: heightField),
            shutter,
            SizedBox(
              width: 128,
              height: 40,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: timer,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
    Widget scrollBody(List<Widget> items, double minHeight) => LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: SizedBox(
          height: math.max(box.maxHeight, minHeight),
          child: Column(children: items),
        ),
      ),
    );
    final minHeight = ios ? _minHeightIos : _minHeightAndroid;
    return scrollBody(<Widget>[header, ...bodyChildren], minHeight);
  }

  /// The viewfinder on a medium or expanded window (C84). Portrait: the
  /// camera across the full width under the step, the four tips in one row
  /// and the controls (Your Height, the shutter, the Timer) from margin to
  /// margin. Landscape: the camera fills the left of the window and the
  /// step, tips and controls stand in the pane beside it.
  Widget _wide(
    BuildContext context, {
    required Widget header,
    required Widget stepIndicator,
    required Widget preview,
    required List<Widget> tips,
    required Widget heightField,
    required Widget shutter,
    required Widget timer,
  }) {
    final colors = context.appColors;
    final window = MediaQuery.sizeOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final inset = margin - AppSpaceTokens.s16;
    final controls = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        SizedBox(width: 128, child: heightField),
        shutter,
        SizedBox(
          width: 128,
          height: 44,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: timer,
          ),
        ),
      ],
    );
    final hairline = Container(height: 1, color: colors.lineHairline);
    if (AdaptiveMetrics.isLandscape(window)) {
      final pane = AdaptiveMetrics.sidePaneWidth(window.width);
      return Column(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: header,
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      margin,
                      AppSpaceTokens.s12,
                      0,
                      AppSpaceTokens.s24,
                    ),
                    child: preview,
                  ),
                ),
                SizedBox(
                  width: pane,
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        AdaptiveMetrics.columnGap,
                        0,
                        margin,
                        AppSpaceTokens.s24,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (box.maxHeight - AppSpaceTokens.s24).clamp(
                            0.0,
                            double.infinity,
                          ),
                        ),
                        // The step and its tips from the card's top, the
                        // controls on the card's foot, as the camera's own
                        // edges, never a block floating mid-pane.
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                const SizedBox(height: AppSpaceTokens.s12),
                                stepIndicator,
                                const SizedBox(height: AppSpaceTokens.s24),
                                hairline,
                                const SizedBox(height: AppSpaceTokens.s16),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: AppSpaceTokens.s12,
                                  children: tips,
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpaceTokens.s32,
                              ),
                              child: controls,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        // The whole step scrolls once large text needs more room than the
        // window has; the camera keeps at least 260 high.
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final chrome =
            44 + 30 + 12 + 24 + 22 * scale + 24 + 40 + 80 * scale + 16;
        final cardHeight = math.max<double>(260, box.maxHeight - chrome);
        return SingleChildScrollView(
          child: Column(
            children: <Widget>[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: header,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  margin,
                  AppSpaceTokens.s4,
                  margin,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    stepIndicator,
                    const SizedBox(height: AppSpaceTokens.s12),
                    SizedBox(height: cardHeight, child: preview),
                    const SizedBox(height: AppSpaceTokens.s24),
                    hairline,
                    const SizedBox(height: AppSpaceTokens.s12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s16,
                      children: <Widget>[
                        for (final tip in tips) Expanded(child: tip),
                      ],
                    ),
                    const SizedBox(height: AppSpaceTokens.s24),
                    controls,
                    const SizedBox(height: AppSpaceTokens.s16),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The height sheet: the tape-ruler row on the 100–230 cm gate.
  Future<void> _editHeight(BuildContext context) {
    return Sheet.show<void>(
      context,
      title: clientName == null
          ? context.l10n.captureHeightLabel
          : context.l10n.clientCaptureHeightLabel(clientName!),
      bodyPadding: EdgeInsets.zero,
      child: _HeightSheet(viewModel: viewModel),
    );
  }
}

/// The height entry shared by the height step and the sheet: the Unit Switch
/// over the Height Field (Figma `Capture · Height`).
class _HeightEntry extends ConsumerWidget {
  const _HeightEntry({required this.viewModel});

  final CaptureViewModel viewModel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(captureViewModelProvider);
    final unit = ref.watch(heightUnitControllerProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        HeightUnitSwitch(
          unit: unit,
          onChanged: (next) => unawaited(
            ref.read(heightUnitControllerProvider.notifier).set(next),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        HeightField(
          label: l10n.heightFieldLabel,
          unit: unit,
          valueCm: state.heightCm,
          onChanged: viewModel.setHeight,
          invalid: state.heightInvalid,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        WeightField(
          label: l10n.weightFieldLabel,
          unit: unit,
          valueKg: state.weightKg,
          onChanged: viewModel.setWeight,
        ),
      ],
    );
  }
}

/// The height sheet: Unit Switch, Height Field and Save on the 100–230 cm
/// gate.
class _HeightSheet extends StatelessWidget {
  const _HeightSheet({required this.viewModel});

  final CaptureViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Figma: 32 px under Save Height on a phone, the home indicator inset
    // included; the iPad card carries its own bottom gap.
    final below = context.windowClass.isCompact
        ? math.max<double>(0, 32 - MediaQuery.paddingOf(context).bottom)
        : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s4,
        AppLayoutTokens.pageMargin,
        below,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _HeightEntry(viewModel: viewModel),
          const SizedBox(height: AppSpaceTokens.s14),
          Button(
            label: l10n.captureHeightSave,
            expand: true,
            onPressed: () {
              if (viewModel.confirmHeight()) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

/// Height step — interposes AFTER the two poses when no height is on file
/// (`user_height_cm`, api.md `POST /measure`), hard-gated to the
/// flows/vault.md 100–230 cm band (an implausible scale input breaks every
/// output; manual-entry ranges stay advisory by contrast). Continue submits
/// the one-request upload.
class _HeightStep extends StatelessWidget {
  const _HeightStep({
    required this.state,
    required this.viewModel,
    required this.onBack,
    this.clientName,
  });

  final String? clientName;

  final CaptureState state;
  final CaptureViewModel viewModel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Why the height step shows again after a submit, else its explainer.
    final notice = switch (state.notice) {
      CaptureNotice.stillMeasuring =>
        clientName == null
            ? l10n.captureStillMeasuring
            : l10n.clientCaptureStillMeasuring(clientName!),
      CaptureNotice.notMeasured =>
        clientName == null
            ? l10n.captureNotMeasured
            : l10n.clientCaptureNotMeasured(clientName!),
      null =>
        clientName == null
            ? l10n.captureHeightBody
            : l10n.clientCaptureHeightBody,
    };
    final heightTitle = clientName == null
        ? l10n.captureHeightTitle
        : l10n.clientCaptureHeightTitle(clientName!);
    if (!context.windowClass.isCompact) {
      // C84: the photo just taken beside or above the height form.
      final colors = context.appColors;
      final type = context.appType;
      final bytes = state.frontPhoto?.bytes;
      return AdaptiveFormPage(
        ground: colors.bgGround,
        media: bytes == null
            ? Image(
                image: AssetImage(OnboardingPage.body.imageAsset),
                fit: BoxFit.cover,
                alignment: OnboardingPage.body.imageAlignment,
                excludeFromSemantics: true,
              )
            : Image(
                image: MemoryImage(bytes),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
        header: AppHeader(
          title: l10n.captureHeaderTitle,
          onBack: onBack,
          backLabel: l10n.captureBack,
        ),
        lead: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s4,
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Text(
                heightTitle,
                style: type.display.copyWith(color: colors.textPrimary),
              ),
              Text(
                notice,
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
        body: _HeightEntry(viewModel: viewModel),
        actions: Button(
          label: l10n.captureHeightContinue,
          expand: true,
          onPressed: viewModel.continueFromHeight,
        ),
      );
    }

    return Column(
      children: <Widget>[
        AppHeader(
          style: AppHeaderStyle.largeTitle,
          title: l10n.captureHeaderTitle,
          heading: heightTitle,
          subtitle: notice,
          onBack: onBack,
          backLabel: l10n.captureBack,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: _HeightEntry(viewModel: viewModel),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin,
            vertical: AppSpaceTokens.s4,
          ),
          child: Button(
            label: l10n.captureHeightContinue,
            expand: true,
            onPressed: viewModel.continueFromHeight,
          ),
        ),
      ],
    );
  }
}

/// Processing step: the constellation card centred, "Measuring…" and the
/// landmark detail line beneath it; not escapable mid-flight (the fake
/// pipeline resolves on its own).
class _ProcessingStep extends StatelessWidget {
  const _ProcessingStep({required this.state, this.clientName});

  final CaptureState state;
  final String? clientName;

  String _body(BuildContext context) {
    final l10n = context.l10n;
    final name = clientName;
    if (state.safetyStarting) {
      return name == null
          ? l10n.captureSafetyStartingBody
          : l10n.clientCaptureSafetyStartingBody(name);
    }
    return name == null
        ? l10n.captureProcessingBody
        : l10n.clientCaptureProcessingBody(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final image = state.displayBytes == null
        ? null
        : MemoryImage(state.displayBytes!);
    if (!context.windowClass.isCompact) {
      // C84: the photo being measured fills the media, the constellation
      // over it, the line beside or under it.
      return AdaptiveMediaPage(
        ground: colors.bgGround,
        actionsPlacement: MediaPageActions.atEnd,
        mediaBuilder: (context, _) {
          final photo = state.frontPhoto?.bytes;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // The front photo, soft behind the landmark card.
              if (photo != null) ...<Widget>[
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                  child: Image(
                    image: MemoryImage(photo),
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
                ),
                ColoredBox(color: colors.overlayScrim),
              ],
              LayoutBuilder(
                builder: (context, box) => Center(
                  child: SizedBox(
                    // The landmark card as large as the media holds (its
                    // 3:4 card), never a small card in a wide ground.
                    width: math.min(box.maxWidth * 0.8, box.maxHeight * 0.66),
                    child: ProcessingConstellation(
                      state: ProcessingState.processing,
                      showStatus: false,
                      image: image,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        copyBuilder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Semantics(
              liveRegion: true,
              child: Text(
                state.safetyStarting
                    ? l10n.captureSafetyStartingTitle
                    : l10n.captureProcessingTitle,
                style: typography.display.copyWith(color: colors.textPrimary),
              ),
            ),
            Text(
              _body(context),
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            // The two photos being measured, under the line.
            if (state.frontPhoto != null && state.sidePhoto != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
                child: Row(
                  spacing: AppSpaceTokens.s16,
                  children: <Widget>[
                    for (final (bytes, label) in <(Uint8List, String)>[
                      (state.frontPhoto!.bytes, l10n.photoCheckFrontPhoto),
                      (state.sidePhoto!.bytes, l10n.photoCheckSidePhoto),
                    ])
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpaceTokens.s8,
                          children: <Widget>[
                            // The photo's own 3:4 shape; it shimmers while
                            // it decodes, never a bare tile.
                            AspectRatio(
                              aspectRatio: 3 / 4,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  context.appRadii.card,
                                ),
                                child: ColoredBox(
                                  color: colors.bgRaised,
                                  child: Image(
                                    image: MemoryImage(bytes),
                                    fit: BoxFit.cover,
                                    excludeFromSemantics: true,
                                    frameBuilder:
                                        (context, child, frame, sync) =>
                                            frame == null && !sync
                                            ? const SkeletonFill()
                                            : child,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              label,
                              style: typography.label.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
        actions: const SizedBox.shrink(),
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpaceTokens.s24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min<double>(constraints.maxWidth, 280);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: ProcessingConstellation(
                    state: ProcessingState.processing,
                    showStatus: false,
                    image: image,
                  ),
                ),
                const SizedBox(height: AppSpaceTokens.s32),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    state.safetyStarting
                        ? l10n.captureSafetyStartingTitle
                        : l10n.captureProcessingTitle,
                    textAlign: TextAlign.center,
                    style: typography.title.copyWith(color: colors.textPrimary),
                  ),
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                Text(
                  _body(context),
                  textAlign: TextAlign.center,
                  style: typography.body.copyWith(color: colors.textSecondary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// QC-fail step — the Photo Check frame: ONE actionable retake instruction
/// (first failure only, per pose — capture-qc.md reporting rule). Retake
/// re-enters the FAILING pose only; `not_measurable` retakes both.
class _QcFailStep extends StatelessWidget {
  const _QcFailStep({
    required this.state,
    required this.viewModel,
    required this.onBack,
    required this.onHelp,
    this.clientName,
  });

  final CaptureState state;
  final CaptureViewModel viewModel;
  final VoidCallback onBack;
  final VoidCallback onHelp;
  final String? clientName;

  @override
  Widget build(BuildContext context) {
    final wire = state.qcFailCode;
    final code = wire == null ? null : QcFailCode.fromWireName(wire);
    if (code == null) return const SizedBox.shrink();

    return PhotoCheckView(
      code: code,
      pose: state.qcFailPose ?? CapturePose.front,
      message: state.qcFailMessage,
      frontBytes: state.frontPhoto?.bytes,
      sideBytes: state.sidePhoto?.bytes,
      onBack: onBack,
      onHelp: onHelp,
      onRetake: viewModel.retakeFailedPose,
      onEnterManually: () => _enterManually(context, viewModel),
      clientName: clientName,
    );
  }
}

/// Unavailable step — the photos were not measured for a reason no QC hint
/// names: the shared error state says what happened and what to do, so a
/// failed send is never a silent return to the height step.
class _UnavailableStep extends StatelessWidget {
  const _UnavailableStep({
    required this.state,
    required this.viewModel,
    required this.onBack,
    this.clientName,
  });

  final CaptureState state;
  final CaptureViewModel viewModel;
  final VoidCallback onBack;
  final String? clientName;

  @override
  Widget build(BuildContext context) => CaptureStatePage.problem(
    context,
    problem: state.problem ?? CaptureProblem.network,
    message: state.problemMessage,
    photo: state.frontPhoto?.bytes,
    onRetry: () => unawaited(viewModel.retrySubmit()),
    onOpenPrivacy: () => unawaited(_openPrivacy(context)),
    onEnterManually: () => _enterManually(context, viewModel),
    onBack: onBack,
    clientName: clientName,
  );

  /// The Privacy switch that turned capture off; back from it the same
  /// photos go again, and the API answers whether the switch is on now.
  Future<void> _openPrivacy(BuildContext context) async {
    await const PrivacySettingsRoute().push<void>(context);
    await viewModel.retrySubmit();
  }
}

/// Results step — Figma `Measurements`: the Women and Men and in and cm
/// switches, one Measurement Row per measure (a value and a chevron that opens
/// the measure to correct it) with the Verify dot on every low-confidence read
/// (capture-qc.md §4), and "Save to Vault" pinned under the list. "Retake
/// Photos" sits after the last row and discards the session; the header's
/// trailing action is Help on iOS and History on Android.
class _ResultsStep extends StatelessWidget {
  const _ResultsStep({
    required this.state,
    required this.viewModel,
    required this.onBack,
    required this.onHelp,
    this.clientName,
  });

  final String? clientName;
  final CaptureState state;
  final CaptureViewModel viewModel;
  final VoidCallback onBack;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context).isIos;
    final session = state.session;
    if (session == null) return const SizedBox.shrink();

    return MeasurementsView(
      title: l10n.vaultTitle,
      eyebrow: clientName == null
          ? l10n.resultsEyebrow
          : l10n.clientResultsEyebrow,
      heading: clientName == null
          ? l10n.resultsHeading
          : l10n.clientResultsHeading(clientName!),
      onBack: onBack,
      trailingLabel: ios ? l10n.captureHelp : l10n.resultsHistory,
      onTrailing: ios
          ? onHelp
          : () => unawaited(const VaultRoute().push<void>(context)),
      animate: true,
      template: state.template,
      onTemplateChanged: state.template == null || state.saving
          ? null
          : (template) => unawaited(viewModel.switchTemplate(template)),
      initialUnit: state.unit,
      onUnitChanged: viewModel.setUnit,
      readout: measurementsStatus(
        context,
        measurements: session.measurements,
        settled: (
          fit: AppFit.fits,
          title: l10n.resultsConfidenceHigh,
          detail: l10n.resultsConfidenceHighDetail,
        ),
      ),
      entries: <MeasurementEntry>[
        for (final measurement in session.measurements)
          (
            name: measurement.name,
            valueCm: measurement.valueCm,
            verify: needsVerify(measurement),
            onTap: () => unawaited(
              showMeasurementEditSheet(
                context,
                name: measurement.name,
                valueCm: measurement.valueCm,
                onSave: (value) =>
                    viewModel.correctMeasurement(measurement.name, value),
              ),
            ),
          ),
      ],
      // The APP-005 privacy line, then the retake, after the last row.
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          HeightSuspectNote(session: session),
          WeightAccuracyNote(session: session),
          Text(
            l10n.captureResultsPrivacyNote,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
          Button(
            label: l10n.resultsRetakePhotos,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: state.saving ? null : viewModel.retakeSession,
          ),
        ],
      ),
      actions: Button(
        label: l10n.resultsSave,
        expand: true,
        loading: state.saving,
        onPressed: viewModel.save,
      ),
    );
  }
}

/// Dev-flavor-only QC selector (§10 documented seam): swaps which
/// `capture_samples.json` scenario each pose's fake capture carries, so
/// the seeded happy path and every fail code — BOTH poses' tables — are
/// reproducible on demand.
class _DevScenarioAction extends ConsumerWidget {
  const _DevScenarioAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    return AppIconButton(
      icon: AppIcons.flask,
      size: AppIconButtonSize.s,
      plain: true,
      semanticLabel: l10n.captureDevScenarioLabel,
      onPressed: () => Sheet.show<void>(
        context,
        title: l10n.captureDevScenarioLabel,
        child: const _DevScenarioList(),
      ),
    );
  }
}

class _DevScenarioList extends ConsumerWidget {
  const _DevScenarioList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final catalog = ref.watch(captureSampleCatalogProvider);
    final viewModel = ref.read(captureViewModelProvider.notifier);
    final camera = ref.read(cameraServiceProvider);
    final fake = camera is CameraServiceFake ? camera : null;

    return switch (catalog) {
      AsyncData(:final value) => ListView(
        shrinkWrap: true,
        children: <Widget>[
          for (final (pose, header) in <(CapturePose, String)>[
            (CapturePose.front, l10n.captureDevScenarioFront),
            (CapturePose.side, l10n.captureDevScenarioSide),
          ]) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s12,
                AppSpaceTokens.s16,
                AppSpaceTokens.s4,
              ),
              child: Text(
                header,
                style: typography.micro12.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.text2,
                ),
              ),
            ),
            for (final sample in value.samplesFor(pose))
              InkWell(
                onTap: () {
                  viewModel.selectDevSample(sample);
                  Navigator.of(context).pop();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s16,
                    vertical: AppSpaceTokens.s10,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          sample.label,
                          style: typography.body14.copyWith(color: colors.text),
                        ),
                      ),
                      if (sample.id ==
                          (pose == CapturePose.front
                              ? fake?.frontSampleId
                              : fake?.sideSampleId))
                        Icon(
                          AppIcons.check,
                          size: AppIconTokens.small,
                          color: colors.accentStart,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
      AsyncError() => const SizedBox.shrink(),
      _ => const Padding(
        padding: EdgeInsets.all(AppSpaceTokens.s24),
        child: Center(child: AppSpinner()),
      ),
    };
  }
}
