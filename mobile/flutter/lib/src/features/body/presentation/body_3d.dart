import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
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
    super.key,
  });

  /// The stage's height, 440 as Figma draws it.
  final double height;

  /// Opens the measuring flow from the empty state; without it no button shows.
  final VoidCallback? onMeasure;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(body3dProvider)
        .when(
          loading: () => _Body3DSkeleton(height: height),
          error: (_, _) => AppBanner(
            message: context.l10n.yourBodyErrorLine,
            tone: BannerTone.warn,
            actionLabel: 'Retry',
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
                ),
        );
  }
}

/// The loading view of [Body3D]: the stage with the body-shaped block and the
/// row of the Front, Side, Back and Reset View controls, so the loaded view
/// lands on the same boxes.
class _Body3DSkeleton extends StatelessWidget {
  const _Body3DSkeleton({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    return Container(
      key: const Key('body3d-loading'),
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Column(
        children: <Widget>[
          const Expanded(child: BodyFigureSkeleton()),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s12,
              AppSpaceTokens.s8,
              AppSpaceTokens.s12,
              AppSpaceTokens.s12,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Skeleton.block(width: 220, height: 36, radius: radii.pill),
                const SizedBox(width: AppSpaceTokens.s8),
                Skeleton.block(width: 96, height: 36, radius: radii.pill),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
