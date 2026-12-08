import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/try_on_stage.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_stage_android.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Where one region's ring, leader and read-out sit on the try-on stage,
/// from the Figma frames: the ring in figure coordinates, the iOS leader and
/// read-out in the shared stage's coordinates and the Android ones inside
/// the Android card.
class _Slot {
  const _Slot({
    required this.ring,
    required this.iosLeader,
    required this.iosOrigin,
    required this.androidLeader,
    required this.androidOrigin,
  });

  final Rect ring;
  final List<Offset> iosLeader;
  final Offset iosOrigin;
  final List<Offset> androidLeader;
  final Offset androidOrigin;
}

/// Bust or chest, waist, hips (frames 29:552 and 37:596).
const List<_Slot> _slots = <_Slot>[
  _Slot(
    ring: Rect.fromLTWH(42, 96, 66, 10.5),
    iosLeader: <Offset>[
      Offset(116, 134.6),
      Offset(174, 134.6),
      Offset(174, 99),
      Offset(206, 99),
    ],
    iosOrigin: Offset(210, 70),
    androidLeader: <Offset>[
      Offset(124.5, 183.6),
      Offset(182.5, 183.6),
      Offset(182.5, 148),
      Offset(214.5, 148),
    ],
    androidOrigin: Offset(219.5, 119),
  ),
  _Slot(
    ring: Rect.fromLTWH(55.5, 131.25, 39, 10.5),
    iosLeader: <Offset>[
      Offset(102.5, 170),
      Offset(174, 170),
      Offset(174, 179),
      Offset(199, 179),
    ],
    iosOrigin: Offset(203, 150),
    androidLeader: <Offset>[
      Offset(111, 219),
      Offset(182.5, 219),
      Offset(182.5, 228),
      Offset(207.5, 228),
    ],
    androidOrigin: Offset(212.5, 199),
  ),
  _Slot(
    ring: Rect.fromLTWH(39.75, 178.5, 70.5, 10.5),
    iosLeader: <Offset>[
      Offset(118, 217),
      Offset(174, 217),
      Offset(174, 263),
      Offset(194, 263),
    ],
    iosOrigin: Offset(198, 234),
    androidLeader: <Offset>[
      Offset(126.5, 266),
      Offset(182.5, 266),
      Offset(182.5, 312),
      Offset(202.5, 312),
    ],
    androidOrigin: Offset(207.5, 283),
  ),
];

int _slotOf(BodyRegion region) => switch (region) {
  BodyRegion.bust || BodyRegion.chest => 0,
  BodyRegion.waist => 1,
  BodyRegion.hips => 2,
};

/// Try On — Figma file A frame 27:295 (iOS) and 37:592 (Android): a look
/// draped on the customer's body with the fit read at each region, the
/// fabric and colour to choose, and "Order Made to Measure".
///
/// The draped stage is drawn only where the server serves renders
/// (`try_on_render`) and the look has one; otherwise the fit is read as a
/// list of read-outs, or a quiet line when the look names no fit point. Save
/// shows only when the look offers a fabric or colour to choose.
///
/// [onBack], [onOrder] and [onTakeMeasurements] default to the router; tests
/// and the routing owner pass their own.
class TryOnScreen extends ConsumerStatefulWidget {
  const TryOnScreen({
    required this.postId,
    this.onBack,
    this.onOrder,
    this.onTakeMeasurements,
    this.platform,
    super.key,
  });

  /// The post whose look is tried on.
  final String postId;
  final VoidCallback? onBack;

  /// "Order Made to Measure": on to the order request for the post.
  final VoidCallback? onOrder;

  /// The no-body state's action: into the capture flow.
  final VoidCallback? onTakeMeasurements;
  final AppPlatform? platform;

  @override
  ConsumerState<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends ConsumerState<TryOnScreen> {
  String? _fabricId;
  String? _colourId;

  void _back() {
    if (widget.onBack != null) return widget.onBack!();
    if (context.canPop()) {
      context.pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  void _order() {
    if (widget.onOrder != null) return widget.onOrder!();
    unawaited(RequestRoute(postId: widget.postId).push<void>(context));
  }

  void _takeMeasurements() {
    if (widget.onTakeMeasurements != null) {
      return widget.onTakeMeasurements!();
    }
    unawaited(const CaptureRoute().push<void>(context));
  }

  Future<void> _save(TryOnLook look) async {
    final saved = await runAction(
      context,
      () => ref
          .read(tryOnRepositoryProvider)
          .saveLook(
            postId: widget.postId,
            fabricId: _fabricId ?? look.initialFabricId,
            colourId: _colourId ?? look.initialColourId,
          ),
    );
    if (saved && mounted) {
      showAppToast(context, context.l10n.tryOnSaved, kind: ToastKind.success);
    }
  }

  // A no-break space holds the eyebrow and heading lines while loading, so
  // the header is the height it will be once the look arrives.
  Widget _header(BuildContext context, {TryOnLook? look}) {
    final l10n = context.l10n;
    return AppHeader(
      style: AppHeaderStyle.largeTitle,
      title: l10n.tryOnTitle,
      eyebrow: look == null
          ? ' '
          : look.city.isEmpty
          ? look.designer
          : l10n.tryOnEyebrow(look.designer, look.city),
      heading: look?.title ?? ' ',
      onBack: _back,
      backLabel: l10n.bodyBack,
      trailing: look == null || !look.hasOptions
          ? null
          : AppHeaderAction(
              label: l10n.tryOnSave,
              onPressed: () => unawaited(_save(look)),
              platform: widget.platform,
            ),
      platform: widget.platform,
    );
  }

  /// Try On on a medium or expanded window (C84): the header across the
  /// page, the stage grown to the room it has, and the fit summary, the
  /// fabric and colour and the order bar beside it in landscape and under it
  /// in portrait; Error and No Body sit centred under the header.
  Widget _wide(BuildContext context, AsyncValue<TryOnData> view) {
    final l10n = context.l10n;
    final ios = AppPlatform.resolve(context, widget.platform).isIos;
    return view.when(
      skipLoadingOnReload: true,
      loading: () => _WideTryOnFrame(
        header: _header(context),
        ios: ios,
        stage: const _TryOnBones(stageOnly: true),
        details: const <Widget>[_TryOnBones(optionsOnly: true)],
        bottom: const _OrderBarBones(),
      ),
      error: (error, stackTrace) => _WideTryOnFrame(
        header: _header(context),
        ios: ios,
        state: FitStateMessage(
          line: l10n.tryOnErrorLine,
          ctaLabel: l10n.tryOnErrorCta,
          onCta: () => ref.invalidate(tryOnViewModelProvider(widget.postId)),
        ),
      ),
      data: (data) {
        final look = data.look;
        if (data.body == null) {
          return _WideTryOnFrame(
            header: _header(context, look: look),
            ios: ios,
            state: EmptyState(
              kind: EmptyStateKind.tryOnBody,
              onCta: _takeMeasurements,
            ),
          );
        }
        final fabricId = _fabricId ?? look.fabrics.firstOrNull?.id;
        final colourId = _colourId ?? look.colours.firstOrNull?.id;
        final drawsRender = look.drawsRender(
          rendersServed: ref.capabilityOn(Capability.tryOnRender),
        );
        return _WideTryOnFrame(
          header: _header(context, look: look),
          ios: ios,
          // Without a draped render the fit is read out where the stage is.
          stage: drawsRender
              ? _Stage(data: data, platform: widget.platform)
              : data.readouts.isNotEmpty
              ? _FitList(readouts: data.readouts)
              : const _NoFitRead(),
          details: <Widget>[
            if (look.sizeLabel.isNotEmpty || look.sizeNote.isNotEmpty)
              _FitSummary(look: look, hug: true),
            _FabricAndColour(
              look: look,
              fabricId: fabricId,
              colourId: colourId,
              onFabric: (id) => setState(() => _fabricId = id),
              onColour: (id) => setState(() => _colourId = id),
            ),
          ],
          paneExtra: <Widget>[
            if (drawsRender && data.readouts.isNotEmpty)
              _FitTable(readouts: data.readouts),
          ],
          bottom: _OrderBar(
            look: look,
            platform: widget.platform,
            onOrder: _order,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final view = ref.watch(tryOnViewModelProvider(widget.postId));
    if (!context.windowClass.isCompact) return _wide(context, view);

    return view.when(
      skipLoadingOnReload: true,
      loading: () => FitScreenFrame(
        header: _header(context),
        bottom: const _OrderBarBones(),
        children: const <Widget>[_TryOnBones()],
      ),
      error: (error, stackTrace) => FitScreenFrame(
        header: _header(context),
        children: <Widget>[
          FitStateMessage(
            line: l10n.tryOnErrorLine,
            ctaLabel: l10n.tryOnErrorCta,
            onCta: () => ref.invalidate(tryOnViewModelProvider(widget.postId)),
          ),
        ],
      ),
      data: (data) {
        final look = data.look;
        if (data.body == null) {
          return FitScreenFrame(
            header: _header(context, look: look),
            children: <Widget>[
              const Spacer(),
              EmptyState(
                kind: EmptyStateKind.tryOnBody,
                onCta: _takeMeasurements,
              ),
            ],
          );
        }
        final fabricId = _fabricId ?? look.initialFabricId;
        final colourId = _colourId ?? look.initialColourId;
        final drawsRender = look.drawsRender(
          rendersServed: ref.capabilityOn(Capability.tryOnRender),
        );
        return FitScreenFrame(
          header: _header(context, look: look),
          bottom: _OrderBar(
            look: look,
            platform: widget.platform,
            onOrder: _order,
          ),
          children: <Widget>[
            if (drawsRender)
              FitStageBlock(
                child: _Stage(data: data, platform: widget.platform),
              )
            else if (data.readouts.isNotEmpty)
              _FitList(readouts: data.readouts)
            else
              const _NoFitRead(),
            if (look.sizeLabel.isNotEmpty || look.sizeNote.isNotEmpty)
              _FitSummary(look: look),
            _FabricAndColour(
              look: look,
              fabricId: fabricId,
              colourId: colourId,
              onFabric: (id) => setState(() => _fabricId = id),
              onColour: (id) => setState(() => _colourId = id),
            ),
          ],
        );
      },
    );
  }
}

/// The page of Try On on a medium or expanded window: [header] across the
/// top, then the [stage] beside the [details] and [bottom] (landscape) or
/// above them (portrait), or a [state] centred in place of all three.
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

  /// Drawn after [details] in the landscape pane only.
  final List<Widget> paneExtra;
  final Widget? bottom;
  final Widget? state;

  /// The most the stage grows past its drawn size: the 12.9 inch iPad's
  /// portrait width.
  static const double _maxScale = 2.4;

  /// The order bar's width at the end of a portrait page.
  static const double _orderWidth = 480;

  /// The pane beside the stage in landscape: 36% of the width, 460 to 500,
  /// so the order bar keeps its price and button on one line at large text
  /// and the stage takes the rest.
  static double _paneWidth(double windowWidth) =>
      (windowWidth * 0.36).clamp(460.0, 500.0).roundToDouble();

  @override
  Widget build(BuildContext context) {
    final window = context.windowSize;
    final margin = AdaptiveMetrics.pageMargin(window.width);
    // The phone parts keep their own 20 px sides.
    final inset = margin - AppSpaceTokens.s20;
    final top = Padding(
      padding: EdgeInsets.symmetric(horizontal: margin - AppSpaceTokens.s16),
      child: header,
    );
    final Widget body;
    if (state != null) {
      body = AdaptiveStateArea(
        header: top,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: state,
        ),
      );
    } else {
      final canvas = ios ? AppTryOnStage.canvas : const Size(372, 500);
      final landscape = AdaptiveMetrics.isLandscape(window);
      // The stage grows to the room it is given, whole, centred in it.
      final stageBox = LayoutBuilder(
        builder: (context, box) {
          final scale = <double>[
            box.maxWidth / canvas.width,
            box.maxHeight / canvas.height,
            _maxScale,
          ].reduce((a, b) => a < b ? a : b);
          // Landscape: from the page margin, the room left going to the
          // gap before the pane.
          return Align(
            alignment: landscape
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            child: SizedBox(
              width: canvas.width * scale,
              height: canvas.height * scale,
              child: FittedBox(
                child: SizedBox.fromSize(size: canvas, child: stage),
              ),
            ),
          );
        },
      );
      final options = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: details,
      );
      final order = bottom == null
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s20,
              ),
              child: bottom,
            );
      final bottomRoom = MediaQuery.paddingOf(context).bottom.clamp(
        AppSpaceTokens.s24,
        double.infinity,
      );
      if (landscape) {
        // Landscape: the stage fills the height at the left; the header
        // tops the pane beside it, with the options and the order bar
        // centred together under it.
        body = Padding(
          padding: EdgeInsets.fromLTRB(margin, 0, inset, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: AppSpaceTokens.s24,
                    bottom: bottomRoom,
                  ),
                  child: stageBox,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s20),
              SizedBox(
                width: _paneWidth(window.width),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    header,
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: bottomRoom),
                        child: LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: box.maxHeight,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  options,
                                  ...paneExtra,
                                  if (order != null) ...<Widget>[
                                    const SizedBox(height: AppSpaceTokens.s32),
                                    order,
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      } else {
        // Portrait: the stage across the page, as large as the room left by
        // the options under it and the order bar at the end of the page.
        body = Column(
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
            if (order != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  inset,
                  AppSpaceTokens.s16,
                  inset,
                  bottomRoom,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: SizedBox(width: _orderWidth, child: order),
                ),
              )
            else
              SizedBox(height: bottomRoom),
          ],
        );
      }
    }
    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(bottom: false, child: body),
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

/// The stage with one callout per read-out: the shared iOS stage, or the
/// Android drawing.
class _Stage extends StatelessWidget {
  const _Stage({required this.data, required this.platform});

  final TryOnData data;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final callouts = <AppTryOnCallout>[];
    for (final readout in data.readouts) {
      final slot = _slots[_slotOf(readout.region)];
      final region = _regionLabel(context, readout.region);
      final tight = readout.fit == FitVerdict.tight;
      callouts.add(
        AppTryOnCallout(
          title: tight ? l10n.tryOnTightAt(region) : l10n.tryOnFitsYou,
          detail: l10n.tryOnRegionDetail(region, formatCm(readout.bodyCm)),
          fit: tight ? AppFit.tight : AppFit.fits,
          ring: slot.ring,
          leader: ios ? slot.iosLeader : slot.androidLeader,
          readoutOrigin: ios ? slot.iosOrigin : slot.androidOrigin,
        ),
      );
    }
    final image = seedMediaImageOrNull(data.look.renderUrl);
    if (ios) {
      return SizedBox(
        width: AppTryOnStage.canvas.width,
        child: AppTryOnStage(
          callouts: callouts,
          image: image,
          previewLabel: l10n.tryOnPreviewTag,
          semanticLabel: data.look.title,
        ),
      );
    }
    return TryOnStageAndroid(
      callouts: callouts,
      image: image,
      previewLabel: l10n.tryOnPreviewTag,
      semanticLabel: data.look.title,
    );
  }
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

/// A look with no draped render and no fit point read against the body.
class _NoFitRead extends StatelessWidget {
  const _NoFitRead();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
        title: l10n.tryOnNoFitTitle,
        body: l10n.tryOnNoFitBody,
      ),
    );
  }
}

/// The fit read-outs as a list beside the stage on an iPad in landscape:
/// each region with the customer's measurement and whether the look fits it.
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
        AppSpaceTokens.s24,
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
          const SizedBox(height: AppSpaceTokens.s4),
          for (final (index, readout) in readouts.indexed) ...<Widget>[
            if (index > 0)
              ColoredBox(
                color: colors.lineHairline,
                child: const SizedBox(height: 1),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpaceTokens.s10,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpaceTokens.s12,
                runSpacing: AppSpaceTokens.s4,
                children: <Widget>[
                  Text(
                    _regionLabel(context, readout.region),
                    style: type.body.copyWith(color: colors.textPrimary),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpaceTokens.s12,
                    runSpacing: AppSpaceTokens.s4,
                    children: <Widget>[
                      Text(
                        formatCm(readout.bodyCm),
                        style: type.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      AppBadge(
                        label: readout.fit == FitVerdict.tight
                            ? l10n.tryOnTightAt(
                                _regionLabel(context, readout.region),
                              )
                            : l10n.tryOnFitsYou,
                        kind: readout.fit == FitVerdict.tight
                            ? AppBadgeKind.tight
                            : AppBadgeKind.fitsYou,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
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
                    style: typography.label.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
          ],
          Expanded(
            child: Text(
              look.sizeNote,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma `Fabric and Colour` (29:619): a fabric pill row and a colour dot
/// row with the chosen colour's name.
class _FabricAndColour extends StatelessWidget {
  const _FabricAndColour({
    required this.look,
    required this.fabricId,
    required this.colourId,
    required this.onFabric,
    required this.onColour,
  });

  final TryOnLook look;
  final String? fabricId;
  final String? colourId;
  final ValueChanged<String> onFabric;
  final ValueChanged<String> onColour;

  Color _tone(AppColors colors, GarmentTone tone) => switch (tone) {
    GarmentTone.indigo => colors.garmentIndigo,
    GarmentTone.rose => colors.garmentRose,
    GarmentTone.sage => colors.garmentSage,
    GarmentTone.ivory => colors.garmentIvory,
  };

  Widget _row(
    BuildContext context, {
    required String label,
    required double labelInset,
    required List<Widget> items,
  }) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 48,
          child: Padding(
            padding: EdgeInsets.only(top: labelInset),
            child: Text(
              label,
              maxLines: 1,
              style: typography.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          ),
        ),
        const SizedBox(width: AppSpaceTokens.s10),
        Expanded(
          child: Wrap(
            spacing: AppSpaceTokens.s10,
            runSpacing: AppSpaceTokens.s8,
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
    final chosen = look.colours
        .where((colour) => colour.id == colourId)
        .firstOrNull;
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
          if (look.fabrics.isNotEmpty)
            _row(
              context,
              label: l10n.tryOnFabric,
              labelInset: 4,
              items: <Widget>[
                for (final fabric in look.fabrics)
                  AppSwatch.fabric(
                    label: fabric.name,
                    selected: fabric.id == fabricId,
                    onPressed: () => onFabric(fabric.id),
                  ),
              ],
            ),
          if (look.fabrics.isNotEmpty && look.colours.isNotEmpty)
            const SizedBox(height: AppSpaceTokens.s8),
          if (look.colours.isNotEmpty)
            _row(
              context,
              label: l10n.tryOnColour,
              labelInset: 6,
              items: <Widget>[
                for (final colour in look.colours)
                  AppSwatch.colour(
                    color: _tone(colors, colour.tone),
                    semanticLabel: colour.name,
                    selected: colour.id == colourId,
                    onPressed: () => onColour(colour.id),
                  ),
                if (chosen != null)
                  Text(
                    chosen.name,
                    style: typography.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
              ],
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
  final VoidCallback onOrder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final l10n = context.l10n;
    return Row(
      children: <Widget>[
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (look.leadDays > 0)
              Text(
                l10n.tryOnReadyIn(look.leadDays),
                maxLines: 1,
                style: typography.caption.copyWith(color: colors.textSecondary),
              ),
            if ((look.priceCents, look.currency) case (
              final int cents,
              final String currency,
            ))
              Text(
                formatMoney(cents, currency: currency),
                maxLines: 1,
                style: typography.heading.copyWith(color: colors.textPrimary),
              ),
          ],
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
    );
  }
}

/// The loading layout: the stage card, the fit summary and the two option
/// rows, in the places the loaded screen puts them.
class _TryOnBones extends StatelessWidget {
  const _TryOnBones({this.stageOnly = false, this.optionsOnly = false});

  /// Only the stage card (the wide page draws it apart from the options).
  final bool stageOnly;

  /// Only the fit summary and the option rows.
  final bool optionsOnly;

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context).isIos;
    final stage = ios ? const Size(353, 400) : const Size(372, 500);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final card = Container(
      width: stage.width,
      height: stage.height,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: ios ? 12 : 20.5,
            top: ios ? 36 : 85,
            child: FitBone(width: 150, height: 330, radius: radii.lg),
          ),
        ],
      ),
    );
    if (stageOnly) return card;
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
            FitBone(width: 147, height: 44, radius: 100),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s6,
                children: <Widget>[
                  FitBone(height: 12, radius: 4),
                  FitBone(width: 150, height: 12, radius: 4),
                ],
              ),
            ),
          ],
        ),
      ),
      const _OptionRowBones(
        label: 48,
        items: <Widget>[
          FitBone(width: 69, height: 28, radius: 100),
          FitBone(width: 69, height: 28, radius: 100),
          FitBone(width: 69, height: 28, radius: 100),
        ],
      ),
      const _OptionRowBones(
        label: 48,
        items: <Widget>[
          FitBone(width: 32, height: 32, radius: 100),
          FitBone(width: 32, height: 32, radius: 100),
          FitBone(width: 32, height: 32, radius: 100),
          FitBone(width: 32, height: 32, radius: 100),
        ],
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
        FitStageBlock(child: card),
        ...options,
      ],
    );
  }
}

/// One fabric or colour row of the loading layout: the label line and its
/// swatches.
class _OptionRowBones extends StatelessWidget {
  const _OptionRowBones({required this.label, required this.items});

  final double label;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        spacing: AppSpaceTokens.s10,
        children: <Widget>[
          FitBone(width: label, height: 12, radius: 4),
          ...items,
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
    return const Row(
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            FitBone(width: 92, height: 12, radius: 4),
            FitBone(width: 84, height: 16, radius: 4),
          ],
        ),
        Expanded(child: FitBone(height: 52, radius: 12)),
      ],
    );
  }
}
