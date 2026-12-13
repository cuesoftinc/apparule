import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show feedPhotoAspect, photoGridTileAspect;
import 'package:material_ui/material_ui.dart';

/// The Figma `Skeleton` set's `kind` axis (54:464).
enum SkeletonKind { line, avatar, media, card, tile, photo, block, bone }

/// The Figma `Skeleton` Tone axis (274:874): Default on the page, On Media
/// over a dark picture.
enum SkeletonTone { defaultTone, onMedia }

/// Skeleton — the Figma `Skeleton` set (54:464); web sibling
/// `Skeleton.tsx`. MI-19: 1.2s linear shimmer, an 8% white overlay sweep;
/// reduced motion renders the static block. `card` composes the PostCard
/// placeholder anatomy (52:288): header, square media, action circles,
/// caption lines.
class Skeleton extends StatelessWidget {
  const Skeleton({
    this.kind = SkeletonKind.line,
    this.tone = SkeletonTone.defaultTone,
    super.key,
  }) : width = null,
       height = null,
       radius = null,
       round = false;

  /// A block of an exact size, 4 px corners (Figma Line) or round (Avatar
  /// at a size other than 44).
  const Skeleton.block({
    required double this.width,
    required double this.height,
    this.round = false,
    this.radius,
    super.key,
  }) : kind = SkeletonKind.block,
       tone = SkeletonTone.defaultTone;

  /// A placeholder block of a known [height] with the large corner (or a
  /// [circle]), so a loading state mirrors the loaded layout.
  const Skeleton.bone({
    required double this.height,
    this.width,
    bool circle = false,
    super.key,
  }) : kind = SkeletonKind.bone,
       tone = SkeletonTone.defaultTone,
       radius = null,
       round = circle;

  final SkeletonKind kind;
  final SkeletonTone tone;
  final double? width;
  final double? height;
  final bool round;

  /// Corner radius of a block; 4 when null.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radii = theme.extension<AppRadii>()!;

    switch (kind) {
      case SkeletonKind.block:
        return _Shimmer(
          height: height,
          width: width,
          radius: round ? radii.pill : radius ?? 4,
        );
      case SkeletonKind.bone:
        return ClipRRect(
          borderRadius: BorderRadius.circular(round ? radii.full : radii.lg),
          child: SizedBox(
            height: height,
            width: width,
            child: const Skeleton(),
          ),
        );
      case SkeletonKind.line:
        return _Shimmer(height: 16, width: double.infinity, radius: radii.card);
      case SkeletonKind.avatar:
        return _Shimmer(height: 44, width: 44, radius: radii.pill);
      case SkeletonKind.media:
        return const AspectRatio(aspectRatio: 1, child: _Shimmer(radius: 0));
      case SkeletonKind.tile:
        // A picture grid cell: the loaded tile's ratio and square corners.
        return const AspectRatio(
          aspectRatio: photoGridTileAspect,
          child: _Shimmer(radius: 0),
        );
      case SkeletonKind.photo:
        // The feed photo: the loaded post's ratio and its square corners.
        return AspectRatio(
          aspectRatio: feedPhotoAspect,
          child: _Shimmer(
            radius: 0,
            onMedia: tone == SkeletonTone.onMedia,
          ),
        );
      case SkeletonKind.card:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpaceTokens.s12,
                end: AppSpaceTokens.s12,
                top: AppSpaceTokens.s8,
              ),
              child: Row(
                children: <Widget>[
                  _Shimmer(height: 32, width: 32, radius: radii.pill),
                  const SizedBox(width: AppSpaceTokens.s12),
                  _Shimmer(height: 12, width: 128, radius: radii.card),
                ],
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            const AspectRatio(aspectRatio: 1, child: _Shimmer(radius: 0)),
            const SizedBox(height: AppSpaceTokens.s12),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                children: <Widget>[
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: i < AppSpaceTokens.s2 ? AppSpaceTokens.s16 : 0,
                      ),
                      child: _Shimmer(
                        height: 24,
                        width: 24,
                        radius: radii.pill,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpaceTokens.s16,
                end: AppSpaceTokens.s16,
                bottom: AppSpaceTokens.s12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _Shimmer(height: 12, width: 96, radius: radii.card),
                  const SizedBox(height: AppSpaceTokens.s8),
                  FractionallySizedBox(
                    widthFactor: 0.75,
                    child: _Shimmer(height: 12, radius: radii.card),
                  ),
                  const SizedBox(height: AppSpaceTokens.s8),
                  _Shimmer(
                    height: 40,
                    width: double.infinity,
                    radius: radii.card,
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }
}

/// SkeletonFill — the Figma `Skeleton` Media, Photo and Tile blocks without
/// their ratio: a sweep that fills whatever box it is given, for a picture
/// slot until its picture arrives (see `SkeletonImage`). Reduced motion
/// renders it still.
class SkeletonFill extends StatelessWidget {
  const SkeletonFill({
    this.tone = SkeletonTone.defaultTone,
    this.radius = 0,
    super.key,
  });

  final SkeletonTone tone;
  final double radius;

  @override
  Widget build(BuildContext context) =>
      _Shimmer(radius: radius, onMedia: tone == SkeletonTone.onMedia);
}

class _Shimmer extends StatefulWidget {
  const _Shimmer({
    required this.radius,
    this.height,
    this.width,
    this.onMedia = false,
  });

  final bool onMedia;
  final double radius;
  final double? height;
  final double? width;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // MI-19: 1.2s linear sweep.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect prefers-reduced-motion: static block, no sweep.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      unawaited(_controller.repeat());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final base = widget.onMedia
        ? colors.overlayMediaTrack
        : colors.lineHairline;

    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(
          height: widget.height,
          width: widget.width,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  // The 8% white overlay sweeps left → right (MI-19).
                  begin: Alignment(
                    AppSpaceTokens.s2 * _controller.value - AppSpaceTokens.s2,
                    0,
                  ),
                  end: Alignment(AppSpaceTokens.s2 * _controller.value, 0),
                  colors: <Color>[
                    base,
                    Color.alphaBlend(AppFixedColors.skeletonSheen, base),
                    base,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
