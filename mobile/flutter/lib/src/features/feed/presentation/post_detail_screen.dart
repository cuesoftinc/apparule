import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_rail.dart';
import 'package:apparule/src/core/ui/app_bar.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// C4 — post detail (pages.md: full-bleed carousel · action rail ·
/// caption · comments entry · Request CTA pinned bottom, safe-area), drawn
/// in the Feed's language: the look's photos with the Action Rail over them,
/// the designer, caption and price beneath. The pinned CTA hands off to C5
/// with this post's designer and pricing context.
class PostDetailScreen extends ConsumerWidget {
  const PostDetailScreen({required this.postId, super.key});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(postDetailViewModelProvider(postId));

    final colors = Theme.of(context).extension<AppColors>()!;

    return Scaffold(
      backgroundColor: colors.bgGround,
      appBar: AppTopBar(
        kind: AppTopBarKind.sub,
        title: l10n.postDetailTitle,
        trailing: AppIconButton(
          icon: LucideIcons.ellipsis,
          plain: true,
          semanticLabel: l10n.postMoreOptions,
          onPressed: () =>
              unawaited(showPostOptionsSheet(context, postId: postId)),
        ),
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            // Deep-linked (`/p/{post_id}` app link) with an empty stack.
            const HomeRoute().go(context);
          }
        },
      ),
      // Value-preserving switch (CLASS 2): the engagement façade
      // invalidates this family on every like/save — the rendered post
      // must survive the rebuild instead of flashing the spinner.
      body: switch (state) {
        AsyncValue(:final value?) => _PostDetailBody(post: value),
        AsyncError(:final error) when isNotFound(error) => NotFoundState(
          title: l10n.postNotFoundTitle,
          line: l10n.postNotFound,
          backLabel: l10n.screenBackLabel,
          onBack: () => leaveScreen(context),
        ),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(postDetailViewModelProvider(postId)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _PostDetailBody extends ConsumerStatefulWidget {
  const _PostDetailBody({required this.post});

  final Post post;

  @override
  ConsumerState<_PostDetailBody> createState() => _PostDetailBodyState();
}

class _PostDetailBodyState extends ConsumerState<_PostDetailBody> {
  final PageController _pages = PageController();
  int _page = 0;
  bool _burst = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _doubleTapLike() {
    // MI-1: double-tap to like — heart burst + fill + light haptic; the
    // accessible like path stays the rail heart.
    final post = widget.post;
    if (!post.liked) {
      unawaited(
        runAction(
          context,
          () =>
              ref.read(engagementActionsProvider.notifier).toggleLike(post.id),
        ),
      );
      AppHaptics.light();
    }
    setState(() => _burst = true);
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _burst = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final city =
        ref.watch(designerLocalityProvider(post.designer.username)).value ?? '';
    final now = ref.watch(clockProvider)();

    return Column(
      children: <Widget>[
        Expanded(
          // pages.md C4: "comments sheet (swipe-up)" — a swipe up over
          // the post body opens C11, same destination as the taps.
          child: GestureDetector(
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) < -600) {
                unawaited(
                  PostCommentsRoute(id: post.id).push<void>(context),
                );
              }
            },
            child: ListView(
              children: <Widget>[
                AspectRatio(
                  aspectRatio: 4 / 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      GestureDetector(
                        onDoubleTap: _doubleTapLike,
                        child: PageView.builder(
                          controller: _pages,
                          itemCount: post.media.length,
                          onPageChanged: (page) => setState(() => _page = page),
                          itemBuilder: (context, index) => AppPhotoSlot(
                            image: seedMediaImage(post.media[index].url),
                            width: double.infinity,
                            height: null,
                            radius: 0,
                            semanticLabel: post.media[index].altText,
                          ),
                        ),
                      ),
                      Positioned(
                        right: AppSpaceTokens.s16,
                        bottom: AppSpaceTokens.s16,
                        // Engagement routes through the façade (CLASS 1)
                        // inside runAction (CLASS 4).
                        child: AppActionRail(
                          likes: formatCount(post.likeCount),
                          comments: formatCount(post.commentCount),
                          // The API carries no save or share counts yet.
                          saves: '',
                          shares: '',
                          likeLabel: post.liked
                              ? l10n.feedUnlikeLabel
                              : l10n.feedLikeLabel,
                          commentLabel: l10n.feedCommentsLabel,
                          saveLabel: post.saved
                              ? l10n.feedUnsaveLabel
                              : l10n.feedSaveLabel,
                          shareLabel: l10n.feedShareLabel,
                          liked: post.liked,
                          saved: post.saved,
                          onLike: () => unawaited(
                            runAction(
                              context,
                              () => ref
                                  .read(engagementActionsProvider.notifier)
                                  .toggleLike(post.id),
                            ),
                          ),
                          onSave: () => unawaited(
                            toggleSaveWithFirstSaveToast(
                              context,
                              ref,
                              postId: post.id,
                              wasSaved: post.saved,
                            ),
                          ),
                          onComment: () => PostCommentsRoute(
                            id: post.id,
                          ).push<void>(context),
                          onShare: () =>
                              unawaited(sharePostLink(context, ref, post.id)),
                        ),
                      ),
                      if (_burst)
                        IgnorePointer(
                          child: Center(
                            child: Icon(
                              LucideIcons.heart,
                              size: 96,
                              color: colors.textOnMedia,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (post.media.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
                    child: Center(
                      child: AppPageDots(
                        page: _page + 1,
                        count: post.media.length,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(AppSpaceTokens.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      AppPressable(
                        onPressed: () => PublicProfileRoute(
                          username: post.designer.username,
                        ).push<void>(context),
                        semanticLabel: l10n.feedViewProfile(
                          post.designer.username,
                        ),
                        excludeSemantics: true,
                        builder: (context, state) => Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: AppSpaceTokens.s8,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    post.designer.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: typography.bodyStrong.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (city.isNotEmpty)
                                  Text(
                                    city,
                                    maxLines: 1,
                                    style: typography.caption.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                            ...appControlOverlays(
                              context,
                              state,
                              radius: BorderRadius.circular(radii.sm),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        post.caption,
                        style: typography.body.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      Row(
                        spacing: AppSpaceTokens.s10,
                        children: <Widget>[
                          Text(
                            postPriceLabel(l10n, post),
                            style: typography.heading.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          Flexible(
                            child: AppBadge(label: l10n.feedMadeToMeasure),
                          ),
                        ],
                      ),
                      Text(
                        l10n.commentsLikeCount(post.likeCount),
                        style: typography.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      if (post.commentCount > 0)
                        AppPressable(
                          onPressed: () => PostCommentsRoute(
                            id: post.id,
                          ).push<void>(context),
                          builder: (context, state) => Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              Text(
                                l10n.postViewAllComments(post.commentCount),
                                style: typography.body.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                              ...appControlOverlays(
                                context,
                                state,
                                radius: BorderRadius.circular(radii.sm),
                              ),
                            ],
                          ),
                        ),
                      Text(
                        formatAgo(post.createdAt, now: now),
                        style: typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      // The composer affordance — tapping opens the C11
                      // sheet with the keyboard-ready composer.
                      AppPressable(
                        onPressed: () =>
                            PostCommentsRoute(id: post.id).push<void>(context),
                        builder: (context, state) => Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpaceTokens.s16,
                              ),
                              alignment: Alignment.centerLeft,
                              decoration: BoxDecoration(
                                color: colors.bgSurface,
                                border: Border.all(color: colors.lineHairline),
                                borderRadius: BorderRadius.circular(radii.md),
                              ),
                              child: Text(
                                l10n.postAddComment,
                                style: typography.body.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            ...appControlOverlays(
                              context,
                              state,
                              radius: BorderRadius.circular(radii.md),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // Request CTA pinned bottom (safe-area) → the C5 stepper.
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface,
            border: Border(top: BorderSide(color: colors.lineHairline)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s12),
              child: Button(
                label: l10n.postRequestCta,
                expand: true,
                onPressed: () =>
                    RequestRoute(postId: post.id).push<void>(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
