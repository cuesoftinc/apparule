import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

// The API is documented on one line, so it runs past 80 columns.
// ignore: lines_longer_than_80_chars
/// Body3D({height = 440, onMeasure, surfaceBuilder, angle, resetCount, onMoved, overlay}) — the signed-in person's own 3D body, fitted to their saved measurements: drag turns it, pinch zooms, [angle] and [resetCount] aim it from outside; it draws a skeleton while it loads, a Retry banner on an error and the empty state (with [onMeasure] as its Take Measurements button) before the first scan, and [overlay] only over the loaded body.
class Body3D extends ConsumerWidget {
  const Body3D({
    this.height = 440,
    this.onMeasure,
    this.surfaceBuilder = modelViewerSurface,
    this.angle = BodyViewAngle.front,
    this.resetCount = 0,
    this.onMoved,
    this.overlay,
    super.key,
  });

  /// The stage's height, 440 as Figma draws it.
  final double height;

  /// Opens the measuring flow from the empty state; without it no button shows.
  final VoidCallback? onMeasure;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  /// The preset view the camera is aimed at.
  final BodyViewAngle angle;

  /// A new count frames the body again as first shown.
  final int resetCount;

  /// The person turned or zoomed the body by hand.
  final VoidCallback? onMoved;

  /// Drawn over the body once it has loaded, never over the skeleton, the
  /// error or the empty state.
  final Widget? overlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(body3dProvider)
        .when(
          loading: () => _Body3DSkeleton(
            height: height,
            building: ref.watch(bodyBuildingProvider),
          ),
          error: (_, _) => AppBanner(
            message: context.l10n.yourBodyErrorLine,
            tone: BannerTone.warn,
            actionLabel: context.l10n.yourBodyViewerRetry,
            onAction: () => ref.invalidate(body3dProvider),
          ),
          data: (model) => model == null
              ? SizedBox(
                  height: height,
                  child: EmptyState(
                    kind: EmptyStateKind.yourBody,
                    onCta: onMeasure,
                  ),
                )
              : BodyViewer3D(
                  key: ValueKey<String>(model.key),
                  modelSource: model.url,
                  height: height,
                  surfaceBuilder: surfaceBuilder,
                  angle: angle,
                  resetCount: resetCount,
                  onMoved: onMoved,
                  overlay: overlay,
                ),
        );
  }
}

/// The row that opens the look sheet: the hairstyle and skin tone the body
/// wears now, or the ask for a tone until one is chosen. Empty until the
/// body has loaded.
class BodyLookRow extends ConsumerWidget {
  const BodyLookRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(body3dProvider).value?.look;
    if (look == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return MenuItem(
      key: const Key('body-look-row'),
      icon: AppIcons.user,
      label: l10n.bodyLookRowTitle,
      detail: look.skinToneChosen
          ? l10n.bodyLookRowDetail(
              bodyHairLabel(l10n, look.hair),
              bodyToneLabel(l10n, look.skinTone),
            )
          : l10n.bodyLookRowAsk,
      onPressed: () => unawaited(
        Sheet.show<void>(
          context,
          title: l10n.bodyLookSheetTitle,
          child: Consumer(
            builder: (context, ref, _) => BodyLookPicker(
              look: ref.watch(body3dProvider).value?.look ?? look,
            ),
          ),
        ),
      ),
    );
  }
}

/// The loading view of [Body3D]: the body-shaped block in the stage, so the
/// loaded body lands on the same box.
class _Body3DSkeleton extends StatelessWidget {
  const _Body3DSkeleton({required this.height, this.building = false});

  final double height;

  /// The server is fitting the body: the stage says so.
  final bool building;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final typography = context.appType;
    return SizedBox(
      key: const Key('body3d-loading'),
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          const BodyFigureSkeleton(standing: true),
          if (building)
            Text(
              context.l10n.yourBodyBuilding,
              key: const Key('body3d-building'),
              textAlign: TextAlign.center,
              style: typography.bodyStrong.copyWith(
                color: colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
