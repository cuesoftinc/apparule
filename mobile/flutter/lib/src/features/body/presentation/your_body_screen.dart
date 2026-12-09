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
import 'package:apparule/src/core/ui/stat.dart';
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
    this.platform,
    this.surfaceBuilder = modelViewerSurface,
    super.key,
  });

  final VoidCallback? onBack;

  /// "Retake": back into the capture flow.
  final VoidCallback? onRetake;

  /// "Try Looks on Your Body": on to the looks to try.
  final VoidCallback? onTryLooks;

  /// The body to draw instead of the newest saved scan (the capture result,
  /// before it is saved).
  final BodyProfile? profile;

  /// Draws "Try Looks on Your Body" under the body; off for an unsaved scan.
  final bool showTryLooks;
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

  Widget _header(BuildContext context, {required bool withRetake}) {
    final l10n = context.l10n;
    return AppHeader(
      style: AppHeaderStyle.largeTitle,
      title: l10n.yourBodyTitle,
      eyebrow: l10n.yourBodyEyebrow(2),
      heading: l10n.yourBodyHeading,
      onBack: _back,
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
      loading: () => FitScreenFrame(
        header: _header(context, withRetake: false),
        bottom: const FitBone(height: 52, radius: 12),
        children: <Widget>[_YourBodyBones(drawStage: viewsServed)],
      ),
      error: (error, stackTrace) => FitScreenFrame(
        header: _header(context, withRetake: false),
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
            header: _header(context, withRetake: false),
            children: <Widget>[
              const Spacer(),
              EmptyState(kind: EmptyStateKind.yourBody, onCta: _retake),
            ],
          );
        }
        return FitScreenFrame(
          header: _header(context, withRetake: true),
          bottom: widget.showTryLooks
              ? Button(
                  label: l10n.yourBodyTryLooks,
                  expand: true,
                  onPressed: _tryLooks,
                  platform: widget.platform,
                )
              : null,
          children: <Widget>[
            if (viewsServed && profile.hasViews)
              FitStageBlock(
                alignment: context.windowClass.isCompact
                    ? Alignment.center
                    : Alignment.centerLeft,
                child: YourBodyStage(
                  key: ValueKey<int>(_viewerAttempt),
                  body: profile,
                  platform: widget.platform,
                  surfaceBuilder: widget.surfaceBuilder,
                  onViewerFailed: () => setState(() => _viewerFailed = true),
                ),
              )
            else
              _RegionMeasurements(body: profile),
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
                  Positioned(
                    left: platform.isIos ? 15 : 17,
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
