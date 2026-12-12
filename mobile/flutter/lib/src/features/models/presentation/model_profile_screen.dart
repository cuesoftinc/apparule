import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_views.dart' show PagedFooter;
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/booking_sheet.dart';
import 'package:apparule/src/features/models/presentation/model_tile.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/features/models/presentation/portfolio_viewer.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A model's portfolio profile: who they are, height and sizes, the walks and
/// shoots they have done, the looks that tag them, and Book for a designer or
/// an organiser aged 18 and over.
class ModelProfileScreen extends ConsumerWidget {
  const ModelProfileScreen({required this.username, super.key});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(modelProfileProvider(username));
    final viewer = ref.watch(signedInViewerProvider).value;
    final own = viewer?.owns(username) ?? false;
    return LivePage(
      title: l10n.modelProfileTitle,
      trailing: own
          ? AppHeaderAction(
              label: l10n.modelEdit,
              onPressed: () =>
                  unawaited(const ModelEditRoute().push<void>(context)),
            )
          : null,
      body: switch (profile) {
        AsyncValue(:final value?) => _ProfileBody(
          profile: value,
          canBook:
              !own &&
              (viewer?.isAdult ?? false) &&
              value.bookable &&
              value.myBookingOpen,
        ),
        AsyncError(:final error) when error is NotFoundError =>
          LiveStateView.noAccess(
            title: l10n.modelNotFoundTitle,
            body: l10n.modelNotFoundBody,
          ),
        AsyncError() => LiveLoadFailed(
          title: l10n.modelLoadFailedTitle,
          onRetry: () => ref.invalidate(modelProfileProvider(username)),
        ),
        _ => const ModelProfileSkeleton(),
      },
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.profile, required this.canBook});

  final ModelProfile profile;
  final bool canBook;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final username = profile.person.username;
    final tagged = ref.watch(modelTaggedLooksProvider(username));
    final taggedList = ref.read(modelTaggedLooksProvider(username).notifier);
    final taggedState = tagged.value;
    final sizes = profile.sizes;
    final sizeStats = <(String, String)>[
      if (sizes.bustCm != null)
        (l10n.modelBust, l10n.modelHeightValue('${sizes.bustCm}')),
      if (sizes.waistCm != null)
        (l10n.modelWaist, l10n.modelHeightValue('${sizes.waistCm}')),
      if (sizes.hipCm != null)
        (l10n.modelHip, l10n.modelHeightValue('${sizes.hipCm}')),
      if (sizes.shoeEu != null)
        (l10n.modelShoe, l10n.miscShoeEu('${sizes.shoeEu}')),
      if (sizes.dress != null && sizes.dress!.isNotEmpty)
        (l10n.modelDress, sizes.dress!),
    ];
    return AppRefreshScrollView(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      onRefresh: () => runAction(context, () async {
        ref.invalidate(modelProfileProvider(username));
        await Future.wait<void>(<Future<void>>[
          ref.read(modelProfileProvider(username).future),
          taggedList.refresh(),
        ]);
      }),
      onNearEnd:
          taggedState != null &&
              taggedState.hasMore &&
              !taggedState.loadingMore &&
              taggedState.loadMoreError == null
          ? () => unawaited(taggedList.loadMore())
          : null,
      slivers: <Widget>[
        SliverList(
          delegate: SliverChildListDelegate(<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                spacing: AppSpaceTokens.s16,
                children: <Widget>[
                  Avatar(
                    name: profile.person.displayName,
                    size: AvatarSize.s64,
                    image: seedMediaImageOrNull(profile.person.avatarUrl),
                    hairline: true,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          profile.person.displayName,
                          style: type.title.copyWith(color: colors.textPrimary),
                        ),
                        if (profile.headline.isNotEmpty)
                          Text(
                            profile.headline,
                            style: type.body.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        if (profile.city case final city? when city.isNotEmpty)
                          Text(
                            city,
                            style: type.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s16),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Wrap(
                spacing: AppSpaceTokens.s24,
                runSpacing: AppSpaceTokens.s12,
                children: <Widget>[
                  AppStat(
                    label: l10n.modelWalks,
                    value: formatCount(profile.walksCount),
                  ),
                  AppStat(
                    label: l10n.modelShoots,
                    value: formatCount(profile.shootsCount),
                  ),
                  if (profile.heightCm != null)
                    AppStat(
                      label: l10n.modelHeight,
                      value: l10n.modelHeightValue('${profile.heightCm}'),
                    ),
                ],
              ),
            ),
            if (profile.bio.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Text(
                  profile.bio,
                  style: type.body.copyWith(color: colors.textPrimary),
                ),
              ),
            if (sizeStats.isNotEmpty) ...<Widget>[
              AppSectionHead(l10n.modelSizesTitle),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                ),
                child: Wrap(
                  spacing: AppSpaceTokens.s24,
                  runSpacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    for (final (label, value) in sizeStats)
                      AppStat(label: label, value: value),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
                0,
              ),
              child: canBook
                  ? Button(
                      label: l10n.modelBook,
                      expand: true,
                      onPressed: () => unawaited(
                        showBookingSheet(context, profile: profile),
                      ),
                    )
                  : Text(
                      profile.bookable ? '' : l10n.modelNotBookable,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
            ),
            AppSectionHead(l10n.modelPortfolio),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: profile.portfolio.isEmpty
                  ? Text(
                      l10n.modelPortfolioEmpty,
                      style: type.body.copyWith(color: colors.textSecondary),
                    )
                  : ModelTiles(
                      shrinkWrap: true,
                      tiles: <ModelTileData>[
                        for (final (index, item) in profile.portfolio.indexed)
                          ModelTileData(
                            title: item.title,
                            meta: item.kind == PortfolioKind.walk
                                ? l10n.modelPortfolioKindWalk
                                : l10n.modelPortfolioKindShoot,
                            imageUrl: item.mediaUrl,
                            onPressed: () => unawaited(
                              showPortfolioViewer(
                                context,
                                initial: index,
                                pictures: <ViewerPicture>[
                                  for (final picture in profile.portfolio)
                                    ViewerPicture(
                                      title: picture.title,
                                      imageUrl: picture.mediaUrl,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            AppSectionHead(l10n.modelTaggedLooks),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: switch (tagged) {
                AsyncValue(:final value?)
                    when value.items.isEmpty && !value.hasMore =>
                  Text(
                    l10n.modelTaggedEmpty,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                AsyncValue(:final value?) => ModelTiles(
                  shrinkWrap: true,
                  tiles: <ModelTileData>[
                    for (final look in value.items)
                      ModelTileData(
                        title: look.caption,
                        meta: look.designer,
                        imageUrl: look.imageUrl,
                        onPressed: () => unawaited(
                          PostDetailRoute(id: look.id).push<void>(context),
                        ),
                      ),
                  ],
                ),
                AsyncError() => Text(
                  l10n.modelLoadFailedTitle,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
                _ => const ModelGridSkeleton(count: 2),
              },
            ),
          ]),
        ),
        if (taggedState != null)
          PagedFooter<TaggedLook>(
            state: taggedState,
            onRetry: () => unawaited(taggedList.retry()),
          ),
      ],
    );
  }
}

/// The model profile loading layout: the header row, the stat row, the
/// button, then the 3:4 portfolio tiles in the grid the loaded page uses.
class ModelProfileSkeleton extends StatelessWidget {
  const ModelProfileSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        0,
        AppSpaceTokens.s16,
        AppSpaceTokens.s24,
      ),
    ),
    children: const <Widget>[
      Row(
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          Skeleton.block(width: 64, height: 64, round: true),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: 160, height: 20),
                Skeleton.block(width: 120, height: 14),
              ],
            ),
          ),
        ],
      ),
      SizedBox(height: AppSpaceTokens.s16),
      Row(
        spacing: AppSpaceTokens.s24,
        children: <Widget>[
          Skeleton.block(width: 56, height: 36),
          Skeleton.block(width: 56, height: 36),
          Skeleton.block(width: 56, height: 36),
        ],
      ),
      SizedBox(height: AppSpaceTokens.s16),
      Skeleton.block(width: double.infinity, height: 52, radius: 26),
      SizedBox(height: AppSpaceTokens.s24),
      ModelGridSkeleton(count: 4),
    ],
  );
}
