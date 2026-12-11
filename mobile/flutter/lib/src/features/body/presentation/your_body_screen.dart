import 'dart:async';

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:apparule/src/features/body/presentation/your_body_view_model.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Your Body — Figma file A frame 27:294 (iOS) and 37:549 (Android): the 3D
/// body built from the saved scan, with bust, waist and hips read-outs, the
/// key measurements, the accuracy note and "Try Looks on Your Body".
///
/// The 3D stage (the figure, its angle thumbs and the Front, Side, Back
/// switch) is drawn only where the server serves body views (`body_views`)
/// and this body has one; otherwise the bust, waist and hips are read out
/// as stats beside the key measurements.
///
/// [onBack], [onRetake] and [onTryLooks] default to the router; tests and the
/// routing owner pass their own.
class YourBodyScreen extends ConsumerStatefulWidget {
  const YourBodyScreen({
    this.onBack,
    this.onRetake,
    this.onTryLooks,
    this.profile,
    this.showTryLooks = true,
    this.showBack = true,
    this.photos = const <({ImageProvider<Object> image, String label})>[],
    this.platform,
    this.surfaceBuilder = modelViewerSurface,
    super.key,
  });

  final VoidCallback? onBack;

  /// The bar's back: off where the page beside it carries the one back of
  /// the window (the capture result's panes).
  final bool showBack;

  /// "Retake": back into the capture flow.
  final VoidCallback? onRetake;

  /// "Try Looks on Your Body": on to the looks to try.
  final VoidCallback? onTryLooks;

  /// The body to draw instead of the newest saved scan (the capture result,
  /// before it is saved).
  final BodyProfile? profile;

  /// Draws "Try Looks on Your Body" under the body; off for an unsaved scan.
  final bool showTryLooks;

  /// The photos the body was built from (the capture result's two), shown
  /// under the read-outs where there is no 3D view to draw.
  final List<({ImageProvider<Object> image, String label})> photos;
  final AppPlatform? platform;
  final BodyViewerSurfaceBuilder surfaceBuilder;

  @override
  ConsumerState<YourBodyScreen> createState() => _YourBodyScreenState();
}

class _YourBodyScreenState extends ConsumerState<YourBodyScreen> {
  bool _viewerFailed = false;
  int _viewerAttempt = 0;

  void _back() {
    if (widget.onBack != null) return widget.onBack!();
    if (context.canPop()) {
      context.pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  void _retake() {
    if (widget.onRetake != null) return widget.onRetake!();
    unawaited(const CaptureRoute().push<void>(context));
  }

  void _tryLooks() {
    if (widget.onTryLooks != null) return widget.onTryLooks!();
    const ExploreRoute().go(context);
  }

  Widget _header(
    BuildContext context, {
    required bool withRetake,
    bool withEyebrow = true,
  }) {
    final l10n = context.l10n;
    return AppHeader(
      style: AppHeaderStyle.largeTitle,
      title: l10n.yourBodyTitle,
      // "Built from Your 2 Photos" only over a body that was built.
      eyebrow: withEyebrow ? l10n.yourBodyEyebrow(2) : null,
      heading: l10n.yourBodyHeading,
      onBack: widget.showBack ? _back : null,
      backLabel: l10n.bodyBack,
      trailing: withRetake
          ? AppHeaderAction(
              label: l10n.yourBodyRetake,
              onPressed: _retake,
              platform: widget.platform,
            )
          : null,
      platform: widget.platform,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final given = widget.profile;
    final body = given != null
        ? AsyncData<BodyProfile?>(given)
        : ref.watch(yourBodyViewModelProvider);

    final viewsServed = ref.capabilityOn(Capability.bodyViews);

    return body.when(
      skipLoadingOnReload: true,
      // No body is built yet: no "Built from Your 2 Photos" over bones.
      loading: () => FitScreenFrame(
        header: _header(context, withRetake: false, withEyebrow: false),
        bottom: const FitBone(height: 52, radius: 12),
        children: <Widget>[_YourBodyBones(drawStage: viewsServed)],
      ),
      error: (error, stackTrace) => FitScreenFrame(
        header: _header(context, withRetake: false, withEyebrow: false),
        children: <Widget>[
          FitStateMessage(
            line: l10n.yourBodyErrorLine,
            ctaLabel: l10n.yourBodyErrorCta,
            onCta: () => ref.invalidate(yourBodyViewModelProvider),
          ),
        ],
      ),
      data: (profile) {
        if (profile == null) {
          return FitScreenFrame(
            header: _header(context, withRetake: false, withEyebrow: false),
            children: <Widget>[
              const Spacer(),
              EmptyState(kind: EmptyStateKind.yourBody, onCta: _retake),
            ],
          );
        }
        return FitScreenFrame(
          header: _header(context, withRetake: true),
          bottom: widget.showTryLooks
              ? _designedWidth(
                  context,
                  Button(
                    label: l10n.yourBodyTryLooks,
                    expand: true,
                    onPressed: _tryLooks,
                    platform: widget.platform,
                  ),
                )
              : null,
          children: <Widget>[
            if (viewsServed && profile.hasViews)
              FitStageBlock(
                alignment: context.windowClass.isCompact
                    ? Alignment.center
                    : AlignmentDirectional.centerStart,
                child: YourBodyStage(
                  key: ValueKey<int>(_viewerAttempt),
                  body: profile,
                  platform: widget.platform,
                  surfaceBuilder: widget.surfaceBuilder,
                  onViewerFailed: () => setState(() => _viewerFailed = true),
                ),
              )
            else ...<Widget>[
              _RegionMeasurements(body: profile),
              if (widget.photos.isNotEmpty) _BuiltFrom(photos: widget.photos),
            ],
            if (_viewerFailed)
              _ViewerFailedNote(
                onRetry: () => setState(() {
                  _viewerFailed = false;
                  _viewerAttempt++;
                }),
              ),
            _KeyMeasurements(body: profile),
            _AccuracyNote(body: profile),
          ],
        );
      },
    );
  }
}

/// "Built from Your 2 Photos": the photos themselves, each in its own 3:4
/// shape with its label, side by side under the read-outs.
class _BuiltFrom extends StatelessWidget {
  const _BuiltFrom({required this.photos});

  final List<({ImageProvider<Object> image, String label})> photos;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          for (final photo in photos)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  AspectRatio(
                    aspectRatio: 3 / 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        context.appRadii.card,
                      ),
                      child: ColoredBox(
                        color: colors.bgRaised,
                        child: Image(
                          image: photo.image,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    photo.label,
                    style: type.label.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The stage's bust (or chest), waist and hips read-outs, as the same stats
/// the key measurements use, where there is no view to draw them on.
class _RegionMeasurements extends StatelessWidget {
  const _RegionMeasurements({required this.body});

  final BodyProfile body;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final torso = body.torsoRegion == BodyRegion.chest
        ? l10n.yourBodyChest
        : l10n.yourBodyBust;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s14,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Expanded(
            child: AppStat(label: torso, value: formatCm(body.torsoCm)),
          ),
          Expanded(
            child: AppStat(
              label: l10n.yourBodyWaist,
              value: formatCm(body.waistCm),
            ),
          ),
          Expanded(
            child: AppStat(
              label: l10n.yourBodyHips,
              value: formatCm(body.hipCm),
            ),
          ),
        ],
      ),
    );
  }
}

/// [button] as on a phone, or at its designed width from the page's start
/// on an iPad window (C84), never stretched across the pane.
Widget _designedWidth(BuildContext context, Widget button) =>
    context.windowClass.isCompact
    ? button
    : Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: button,
        ),
      );

/// Figma `Key Measurements` (29:344): height, shoulder and trouser length.
class _KeyMeasurements extends ConsumerWidget {
  const _KeyMeasurements({required this.body});

  final BodyProfile body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final heightUnit = ref.watch(heightUnitControllerProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s14,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: AppStat(
              label: l10n.yourBodyHeight,
              value: formatHeight(body.heightCm, heightUnit),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: AppStat(
              label: l10n.yourBodyShoulder,
              value: formatCm(body.shoulderCm),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: AppStat(
              label: l10n.yourBodyTrouserLength,
              value: formatCm(body.trouserLengthCm),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma `Accuracy Note` (29:354): the accuracy chip and the fit-read line.
/// The chip shows only once an accuracy is published.
class _AccuracyNote extends StatelessWidget {
  const _AccuracyNote({required this.body});

  final BodyProfile body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final l10n = context.l10n;
    final accuracy = body.accuracyCm;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        children: <Widget>[
          if (accuracy != null) ...<Widget>[
            AppBadge(
              label: l10n.yourBodyAccuracy(formatCm(accuracy)),
              kind: AppBadgeKind.fitsYou,
            ),
            const SizedBox(width: AppSpaceTokens.s12),
          ],
          Expanded(
            child: Text(
              l10n.yourBodyAccuracyNote,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewerFailedNote extends StatelessWidget {
  const _ViewerFailedNote({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              l10n.yourBodyViewerFailed,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ),
          Button(
            label: l10n.yourBodyViewerRetry,
            kind: ButtonKind.ghost,
            size: ButtonSize.sm,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// The loading layout: the stage card (or, where the server serves no body
/// views, the region stats), the three key measurements and the accuracy
/// line, in the places the loaded screen puts them.
class _YourBodyBones extends StatelessWidget {
  const _YourBodyBones({required this.drawStage});

  final bool drawStage;

  @override
  Widget build(BuildContext context) {
    final platform = AppPlatform.resolve(context);
    final stage = platform.isIos ? const Size(353, 440) : const Size(372, 520);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    const stats = Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s14,
        AppSpaceTokens.s20,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: FitBone(height: 40)),
          SizedBox(width: AppSpaceTokens.s12),
          Expanded(child: FitBone(height: 40)),
          SizedBox(width: AppSpaceTokens.s12),
          Expanded(child: FitBone(height: 40)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!drawStage) stats,
        if (drawStage)
          FitStageBlock(
            child: Container(
              width: stage.width,
              height: stage.height,
              decoration: BoxDecoration(
                color: colors.bgSurface,
                border: Border.all(color: colors.lineHairline),
                borderRadius: BorderRadius.circular(radii.xl),
              ),
              child: Stack(
                children: <Widget>[
                  PositionedDirectional(
                    start: platform.isIos ? 15 : 17,
                    top: platform.isIos ? 43 : 61,
                    child: FitBone(
                      width: platform.isIos ? 200 : 220,
                      height: platform.isIos ? 327 : 359,
                      radius: radii.lg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        stats,
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
            AppSpaceTokens.s20,
            0,
          ),
          child: FitBone(height: 28, radius: 100),
        ),
      ],
    );
  }
}

/// Your Body as the top band of the Measurement Vault on a medium iPad
/// window (portrait; C84): the 3D stage at its designed size on the left
/// and, beside it, the heading, the key measurements stacked, the accuracy
/// note and "Try Looks on Your Body". The vault's own header and Retake
/// carry the way back and the retake. Loading draws the stage and the
/// read-outs as blocks; an error offers Try Again; no body yet says so.
class YourBodyBand extends ConsumerStatefulWidget {
  const YourBodyBand({
    this.onTryLooks,
    this.platform,
    this.surfaceBuilder = modelViewerSurface,
    super.key,
  });

  final VoidCallback? onTryLooks;
  final AppPlatform? platform;
  final BodyViewerSurfaceBuilder surfaceBuilder;

  @override
  ConsumerState<YourBodyBand> createState() => _YourBodyBandState();
}

class _YourBodyBandState extends ConsumerState<YourBodyBand> {
  bool _viewerFailed = false;
  int _viewerAttempt = 0;

  void _tryLooks() {
    if (widget.onTryLooks != null) return widget.onTryLooks!();
    const ExploreRoute().go(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final heightUnit = ref.watch(heightUnitControllerProvider);
    final state = ref.watch(yourBodyViewModelProvider);
    final platform = AppPlatform.resolve(context, widget.platform);
    final stageSize = platform.isIos
        ? const Size(353, 440)
        : const Size(372, 520);
    final body = state.value;

    Widget heading({required bool built}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s4,
      children: <Widget>[
        Text(
          l10n.yourBodyHeading,
          style: type.heading.copyWith(color: colors.textPrimary),
        ),
        if (built)
          Text(
            l10n.yourBodyEyebrow(body?.photoCount ?? 2),
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
      ],
    );

    final Widget stage;
    final List<Widget> side;
    if (body != null) {
      stage = YourBodyStage(
        key: ValueKey<int>(_viewerAttempt),
        body: body,
        platform: widget.platform,
        surfaceBuilder: widget.surfaceBuilder,
        onViewerFailed: () => setState(() => _viewerFailed = true),
      );
      final accuracy = body.accuracyCm;
      side = <Widget>[
        heading(built: true),
        AppStat(
          label: l10n.yourBodyHeight,
          value: formatHeight(body.heightCm, heightUnit),
        ),
        AppStat(label: l10n.yourBodyShoulder, value: formatCm(body.shoulderCm)),
        AppStat(
          label: l10n.yourBodyTrouserLength,
          value: formatCm(body.trouserLengthCm),
        ),
        if (accuracy != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppBadge(
              label: l10n.yourBodyAccuracy(formatCm(accuracy)),
              kind: AppBadgeKind.fitsYou,
            ),
          ),
        Text(
          l10n.yourBodyAccuracyNote,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        if (_viewerFailed)
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.yourBodyViewerFailed,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ),
              Button(
                label: l10n.yourBodyViewerRetry,
                kind: ButtonKind.ghost,
                size: ButtonSize.sm,
                onPressed: () => setState(() {
                  _viewerFailed = false;
                  _viewerAttempt++;
                }),
              ),
            ],
          ),
        const SizedBox(height: AppSpaceTokens.s4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Button(
            label: l10n.yourBodyTryLooks,
            expand: true,
            onPressed: _tryLooks,
            platform: widget.platform,
          ),
        ),
      ];
    } else if (state.hasError) {
      stage = _BandStageBox(size: stageSize);
      side = <Widget>[
        heading(built: false),
        Text(
          l10n.yourBodyErrorLine,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Button(
            label: l10n.yourBodyErrorCta,
            kind: ButtonKind.secondary,
            onPressed: () => ref.invalidate(yourBodyViewModelProvider),
          ),
        ),
      ];
    } else if (state.isLoading) {
      stage = _BandStageBox(size: stageSize, bone: true);
      side = const <Widget>[
        FitBone(height: 28, width: 180),
        FitBone(height: 40, width: 120),
        FitBone(height: 40, width: 120),
        FitBone(height: 40, width: 120),
        FitBone(height: 28, radius: 100),
      ];
    } else {
      // No scan with photos yet: the body is built by the next scan, which
      // the vault's Retake starts.
      stage = _BandStageBox(size: stageSize);
      side = <Widget>[
        heading(built: false),
        Text(
          EmptyStateKind.yourBody.title(context.l10n),
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        Text(
          EmptyStateKind.yourBody.body(context.l10n),
          style: type.body.copyWith(color: colors.textSecondary),
        ),
      ];
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: stageSize.width,
          height: stageSize.height,
          child: FittedBox(fit: BoxFit.scaleDown, child: stage),
        ),
        const SizedBox(width: AppSpaceTokens.s24),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s16,
              children: side,
            ),
          ),
        ),
      ],
    );
  }
}

/// The stage card's frame with no body in it (a skeleton while loading).
class _BandStageBox extends StatelessWidget {
  const _BandStageBox({required this.size, this.bone = false});

  final Size size;
  final bool bone;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radii = context.appRadii;
    return Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      child: bone
          ? Skeleton.block(
              width: double.infinity,
              height: double.infinity,
              radius: radii.lg,
            )
          : null,
    );
  }
}
