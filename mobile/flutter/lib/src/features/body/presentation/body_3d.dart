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
import 'package:apparule/src/features/body/domain/body_profile.dart';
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
    this.lookPicker = false,
    super.key,
  });

  /// The stage's height, 440 as Figma draws it.
  final double height;

  /// Opens the measuring flow from the empty state; without it no button shows.
  final VoidCallback? onMeasure;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  /// Draws the look picker (hairstyle, hair colour, skin tone) under the body:
  /// the Measure tab's panel.
  final bool lookPicker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(body3dProvider)
        .when(
          loading: () =>
              _Body3DSkeleton(height: height, reserveLookRow: lookPicker),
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
              : _withLook(
                  BodyViewer3D(
                    key: ValueKey<String>(model.key),
                    modelSource: model.url,
                    height: height,
                    surfaceBuilder: surfaceBuilder,
                  ),
                  model,
                ),
        );
  }
}

extension on Body3D {
  /// The viewer, with the look row under it when [Body3D.lookPicker] is set.
  Widget _withLook(Widget viewer, Body3DModel model) {
    if (!lookPicker) return viewer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        viewer,
        const SizedBox(height: kLookRowGap),
        _LookRow(look: model.look),
      ],
    );
  }
}

/// The gap between the stage and the look row, and the row's height: the
/// loading view reserves both, so nothing moves when the body arrives.
const double kLookRowGap = AppSpaceTokens.s16;
const double kLookRowHeight = 52;

/// The row under the body that opens the look sheet: the hairstyle and skin
/// tone it wears now, or the ask for a tone until one is chosen.
class _LookRow extends StatelessWidget {
  const _LookRow({required this.look});

  final BodyLook look;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kLookRowHeight),
      child: MenuItem(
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
      ),
    );
  }
}

/// The loading view of [Body3D]: the stage with the body-shaped block and the
/// row of the Front, Side, Back and Reset View controls, so the loaded view
/// lands on the same boxes.
class _Body3DSkeleton extends StatelessWidget {
  const _Body3DSkeleton({required this.height, this.reserveLookRow = false});

  final double height;
  final bool reserveLookRow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final stage = Container(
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
    if (!reserveLookRow) return stage;
    return Column(
      children: <Widget>[
        stage,
        const SizedBox(height: kLookRowGap + kLookRowHeight),
      ],
    );
  }
}
