import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/person_row_skeleton.dart';
import 'package:apparule/src/core/ui/section_head_skeleton.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text_line.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/presentation/designer_row.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The designers Home's side column suggests (web `useSuggestions`).
final FutureProvider<List<DesignerSummary>> suggestedDesignersProvider =
    FutureProvider<List<DesignerSummary>>(
      (ref) => ref.watch(postRepositoryProvider).suggestedDesigners(),
    );

/// How many suggested designers the side column lists (web `slice(0, 3)`).
const int _suggestedShown = 3;

/// The side column beside the Home feed from 1024 (web `FeedSidebar`, the
/// Figma `Side Column`): the measurement freshness card, then Suggested
/// Designers with See All and a Person Row each. Loading draws the card, the
/// head and the rows in their places.
class HomeSideColumn extends ConsumerWidget {
  const HomeSideColumn({this.hideFreshness = false, super.key});

  /// The feed failed to load: the card steps aside (Figma error frame).
  final bool hideFreshness;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final suggestions = ref.watch(suggestedDesignersProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
      child: switch (suggestions) {
        AsyncValue(:final value?) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s16,
          children: <Widget>[
            if (!hideFreshness) const _FreshnessCard(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSectionHead(
                  l10n.homeSideSuggestedTitle,
                  actionLabel: l10n.discoverSeeAll,
                  onAction: () => const ExploreRoute().go(context),
                ),
                if (value.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s16,
                    ),
                    child: Text(
                      l10n.homeSideSuggestedEmpty,
                      style: context.appType.caption.copyWith(
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (final designer in value.take(_suggestedShown))
                    DesignerRow(designer: designer),
              ],
            ),
          ],
        ),
        AsyncError() => const SizedBox.shrink(),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s16,
          children: <Widget>[
            if (!hideFreshness) const _FreshnessCardSkeleton(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHeadSkeleton(),
                for (var i = 0; i < _suggestedShown; i++)
                  const PersonRowSkeleton(),
              ],
            ),
          ],
        ),
      },
    );
  }
}

/// The freshness card before it loads: its 74 high bordered frame with the
/// avatar, the two lines and the action.
class _FreshnessCardSkeleton extends StatelessWidget {
  const _FreshnessCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 74),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(context.appRadii.lg),
          border: Border.all(color: context.appColors.lineHairline),
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            const Skeleton(kind: SkeletonKind.avatar),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SkeletonTextLine(style: type.bodyStrong, width: 140),
                  SkeletonTextLine(style: type.caption, width: 100),
                ],
              ),
            ),
            const Skeleton.block(width: 56, height: 16),
          ],
        ),
      ),
    );
  }
}

/// The freshness card (MI-11): the viewer's avatar in the freshness ring,
/// "Your Measurements", when they were measured and Retake (Measure with
/// none yet), all opening the vault.
class _FreshnessCard extends ConsumerWidget {
  const _FreshnessCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final sessions = ref.watch(vaultViewModelProvider).value;
    final profile = ref.watch(profileViewModelProvider).value?.profile;
    final latest = (sessions == null || sessions.isEmpty)
        ? null
        : sessions.first;
    final days = latest == null
        ? null
        : ref.watch(clockProvider)().difference(latest.createdAt).inDays;
    final ring = switch (days) {
      null => AvatarRing.gray,
      < 30 => AvatarRing.gradient,
      <= 90 => AvatarRing.amber,
      _ => AvatarRing.gray,
    };
    final measured = days == null
        ? l10n.homeSideNoMeasurements
        : days < 1
        ? l10n.vaultEyebrowToday
        : l10n.vaultEyebrowDays(days);
    final action = latest == null ? l10n.homeSideMeasure : l10n.vaultRetake;
    return AppTapArea(
      onPressed: () => unawaited(const VaultRoute().push<void>(context)),
      radius: BorderRadius.circular(context.appRadii.lg),
      semanticLabel: '${l10n.vaultHeading}, $measured',
      dim: false,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 74),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(context.appRadii.lg),
          border: Border.all(color: colors.lineHairline),
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Avatar(
              name: profile?.displayName ?? '',
              ring: ring,
              image: seedMediaImageOrNull(profile?.avatarUrl),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    l10n.vaultHeading,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    measured,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Text(
              action,
              maxLines: 1,
              style: type.button.copyWith(color: colors.accentPressed),
            ),
          ],
        ),
      ),
    );
  }
}
