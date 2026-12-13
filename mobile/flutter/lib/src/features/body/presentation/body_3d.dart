import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

// The API is documented on one line, so it runs past 80 columns.
// ignore: lines_longer_than_80_chars
/// Body3D({height = 440, onMeasure, surfaceBuilder}) — the signed-in person's own 3D body, fitted to their saved measurements: drag turns it, pinch zooms, Reset View frames it again; it draws a skeleton while it loads, a Retry banner on an error and the empty state (with [onMeasure] as its Take Measurements button) before the first scan.
class Body3D extends ConsumerWidget {
  const Body3D({
    this.height = 440,
    this.onMeasure,
    this.surfaceBuilder = modelViewerSurface,
    this.flat = false,
    super.key,
  });

  /// The stage's height, 440 as Figma draws it.
  final double height;

  /// Opens the measuring flow from the empty state; without it no button shows.
  final VoidCallback? onMeasure;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  /// Edge to edge, with no card chrome (the Measure tab's stage).
  final bool flat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(body3dProvider)
        .when(
          loading: () => _Body3DSkeleton(
            height: height,
            flat: flat,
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
                  flat: flat,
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

/// The loading view of [Body3D]: the stage with the body-shaped block and the
/// row of the Front, Side, Back and Reset View controls, so the loaded view
/// lands on the same boxes.
class _Body3DSkeleton extends StatelessWidget {
  const _Body3DSkeleton({
    required this.height,
    this.flat = false,
    this.building = false,
  });

  final double height;
  final bool flat;

  /// The server is fitting the body: the stage says so.
  final bool building;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final stage = Container(
      key: const Key('body3d-loading'),
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: flat
          ? const BoxDecoration()
          : BoxDecoration(
              color: colors.bgSurface,
              border: Border.all(color: colors.lineHairline),
              borderRadius: BorderRadius.circular(radii.xl),
            ),
      child: Column(
        children: <Widget>[
          Expanded(
            child: building
                ? Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      const BodyFigureSkeleton(),
                      Text(
                        context.l10n.yourBodyBuilding,
                        key: const Key('body3d-building'),
                        textAlign: TextAlign.center,
                        style: typography.bodyStrong.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  )
                : const BodyFigureSkeleton(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s12,
              AppSpaceTokens.s8,
              AppSpaceTokens.s12,
              AppSpaceTokens.s12,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Skeleton.block(width: 220, height: 36, radius: radii.pill),
                  Skeleton.block(width: 96, height: 36, radius: radii.pill),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return stage;
  }
}
