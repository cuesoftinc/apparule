import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/progress.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:material_ui/material_ui.dart';

/// One to five stars, read-only: the stars up to [value] filled.
class Stars extends StatelessWidget {
  const Stars({required this.value, this.size = 16, super.key});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      label: context.l10n.reviewStarsLabel(value.round()),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s2,
        children: <Widget>[
          for (var n = 1; n <= 5; n++)
            Icon(
              n <= value.round()
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              size: size,
              color: n <= value.round()
                  ? colors.stateTight
                  : colors.textSecondary.withValues(alpha: 0.5),
            ),
        ],
      ),
    );
  }
}

/// The five tappable stars of the review form, each a 44 pt target.
class StarPicker extends StatelessWidget {
  const StarPicker({required this.value, required this.onChanged, super.key});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final words = <String>[
      l10n.reviewStarWord1,
      l10n.reviewStarWord2,
      l10n.reviewStarWord3,
      l10n.reviewStarWord4,
      l10n.reviewStarWord5,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            for (var n = 1; n <= 5; n++)
              AppTapArea(
                onPressed: () => onChanged(n),
                radius: BorderRadius.circular(AppRadiusTokens.full),
                semanticLabel: l10n.reviewStarsLabel(n),
                selected: value == n,
                builder: (context, state) => SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    n <= value
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: AppIconTokens.lg,
                    color: n <= value
                        ? colors.stateTight
                        : colors.textSecondary.withValues(alpha: 0.6),
                  ),
                ),
              ),
          ],
        ),
        Text(
          value > 0 ? words[value - 1] : l10n.reviewStarPrompt,
          style: context.appType.caption.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// A review: who wrote it, the stars, the words, the photos and the
/// designer's one reply, with Reply for the designer and Report for anyone
/// who did not write it.
class ReviewCard extends StatelessWidget {
  const ReviewCard({
    required this.review,
    required this.designerName,
    this.onReply,
    this.onReport,
    super.key,
  });

  final Review review;
  final String designerName;
  final VoidCallback? onReply;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    Widget action(IconData icon, String label, VoidCallback onTap) =>
        AppTapArea(
          onPressed: onTap,
          radius: BorderRadius.circular(AppRadiusTokens.lg),
          semanticLabel: label,
          builder: (context, state) => Padding(
            // 20 of text and 12 above and below: a 44 target.
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s8,
              vertical: AppSpaceTokens.s12,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s6,
              children: <Widget>[
                Icon(
                  icon,
                  size: AppIconTokens.small,
                  color: colors.textSecondary,
                ),
                Text(
                  label,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppLayoutTokens.blockGap),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayoutTokens.itemGap,
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Avatar(name: review.reviewer, size: AvatarSize.s32),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      review.mine ? l10n.reviewByYou : review.reviewer,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      formatMonthDay(review.createdAt),
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              Stars(value: review.rating.toDouble()),
            ],
          ),
          Text(
            review.body,
            style: type.body.copyWith(color: colors.textPrimary),
          ),
          if (review.photos.isNotEmpty)
            SizedBox(
              height: 80,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: review.photos.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: AppSpaceTokens.s8),
                itemBuilder: (context, index) => Semantics(
                  label: l10n.reviewPhotoLabel,
                  image: true,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(context.appRadii.md),
                    child: Image(
                      image: seedMediaImage(review.photos[index].url),
                      width: 80,
                      height: 80,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            ),
          if (review.reply case final reply?)
            Container(
              key: const ValueKey<String>('review-reply'),
              margin: const EdgeInsetsDirectional.only(
                start: AppSpaceTokens.s16,
              ),
              padding: const EdgeInsetsDirectional.only(
                start: AppSpaceTokens.s12,
              ),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colors.lineStrong, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.reviewReplyFrom(designerName),
                    style: type.caption.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    reply.body,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          if ((review.canReply && onReply != null) ||
              (!review.mine && onReport != null))
            Row(
              children: <Widget>[
                if (review.canReply && onReply != null)
                  action(AppIcons.reply, l10n.reviewReply, onReply!),
                if (!review.mine && onReport != null)
                  action(AppIcons.flag, l10n.reviewReport, onReport!),
              ],
            ),
        ],
      ),
    );
  }
}

/// A review before it loads, as [ReviewCard] lays it out: the 32 avatar with
/// the name over the date and the stars, two lines of words, and the 44 tall
/// action row, between the same 20 above and below and the hairline.
class ReviewCardSkeleton extends StatelessWidget {
  const ReviewCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppLayoutTokens.blockGap),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.appColors.lineHairline),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayoutTokens.itemGap,
          children: <Widget>[
            Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                const Skeleton.block(width: 32, height: 32, round: true),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SkeletonTextLine(style: type.bodyStrong, width: 120),
                      SkeletonTextLine(style: type.caption, width: 72),
                    ],
                  ),
                ),
                const Skeleton.block(width: 88, height: 16),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SkeletonTextLine(style: type.body),
                SkeletonTextLine(style: type.body, width: 240),
              ],
            ),
            SizedBox(
              // The Report action: its 12 padding above and below a caption.
              height:
                  SkeletonTextLine.slot(type.caption) + 2 * AppSpaceTokens.s12,
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Skeleton.block(width: 64, height: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The average, the stars, the count and the bar for each star count.
class RatingSummaryView extends StatelessWidget {
  const RatingSummaryView({required this.rating, super.key});

  final RatingSummary rating;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Row(
      spacing: AppSpaceTokens.s20,
      children: <Widget>[
        Column(
          children: <Widget>[
            Text(
              rating.count > 0 ? rating.average.toStringAsFixed(1) : '–',
              style: type.title.copyWith(
                color: colors.textPrimary,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
            Stars(value: rating.average),
            Text(
              l10n.reviewsCount(rating.count),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
        Expanded(
          child: Column(
            spacing: AppSpaceTokens.s4,
            children: <Widget>[
              for (var n = 5; n >= 1; n--)
                Row(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    SizedBox(
                      width: 12,
                      child: Text(
                        '$n',
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: AppProgressBar(
                        height: 6,
                        value: rating.count == 0
                            ? 0
                            : rating.stars[n - 1] / rating.count,
                        color: colors.stateTight,
                        trackColor: colors.lineHairline,
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${rating.stars[n - 1]}',
                        textAlign: TextAlign.end,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The summary before it loads, as [RatingSummaryView] lays it out: the
/// average over the stars and the count, and a bar for each star count.
class RatingSummarySkeleton extends StatelessWidget {
  const RatingSummarySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Row(
        spacing: AppSpaceTokens.s20,
        children: <Widget>[
          Column(
            children: <Widget>[
              SkeletonTextLine(style: type.title, width: 48),
              const Skeleton.block(width: 88, height: 16),
              SkeletonTextLine(style: type.caption, width: 56),
            ],
          ),
          Expanded(
            child: Column(
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                for (var n = 5; n >= 1; n--)
                  Row(
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      SizedBox(
                        width: 12,
                        child: SkeletonTextLine(style: type.caption, width: 8),
                      ),
                      const Expanded(
                        child: Skeleton.block(
                          width: double.infinity,
                          height: 6,
                          radius: 3,
                        ),
                      ),
                      SizedBox(
                        width: 24,
                        child: SkeletonTextLine(style: type.caption, width: 16),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
