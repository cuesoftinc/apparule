import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:material_ui/material_ui.dart';

/// The loading drawing of a profile header: avatar and a line over the card
/// block, the loaded layout's proportions.
class ProfileHeaderSkeleton extends StatelessWidget {
  const ProfileHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.all(AppSpaceTokens.s16),
      ),
      children: const <Widget>[
        Row(
          children: <Widget>[
            Skeleton(kind: SkeletonKind.avatar),
            SizedBox(width: AppSpaceTokens.s16),
            Expanded(child: Skeleton()),
          ],
        ),
        SizedBox(height: AppSpaceTokens.s16),
        Skeleton(kind: SkeletonKind.card),
      ],
    );
  }
}

/// A profile count: the figure over its label; tappable when [onTap] is set.
class ProfileStatColumn extends StatelessWidget {
  const ProfileStatColumn({
    required this.value,
    required this.label,
    this.onTap,
    super.key,
  });

  final int value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final radii = theme.extension<AppRadii>()!;

    final column = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
      child: Column(
        children: <Widget>[
          Text(
            formatCount(value),
            style: typography.bodyStrong.copyWith(
              color: colors.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
    if (onTap == null) return column;
    return AppPressable(
      onPressed: onTap,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          column,
          ...appControlOverlays(
            context,
            state,
            radius: BorderRadius.circular(radii.md),
          ),
        ],
      ),
    );
  }
}

/// One post of the profile grid, opening its detail.
class ProfileGridTile extends StatelessWidget {
  const ProfileGridTile({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return AppPressable(
      semanticLabel: post.media.first.altText,
      onPressed: () => PostDetailRoute(id: post.id).push<void>(context),
      builder: (context, state) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(
            color: colors.lineHairline,
            child: Image(
              image: seedMediaImage(post.media.first.url),
              fit: BoxFit.cover,
            ),
          ),
          ...appControlOverlays(context, state, radius: BorderRadius.zero),
        ],
      ),
    );
  }
}
