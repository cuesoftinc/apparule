import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_bar.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// C9 — designer public profile (canvas 267:8539; pages.md B6): story-
/// ring avatar, graph-derived counts (followers/following open C12),
/// bio, the MI-7 Follow morph (gradient ⇄ quiet with the unfollow
/// confirm) beside the quiet "Request an outfit" CTA (→ C5 over the
/// newest post — never a blank compose), and the published grid alone —
/// saved is viewer-private, so other viewers never see tabs
/// ([Decided 2026-07-20]). Regular users render the private-vault
/// variant instead.
class PublicProfileScreen extends ConsumerWidget {
  const PublicProfileScreen({required this.username, super.key});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(publicProfileViewModelProvider(username));

    return Scaffold(
      appBar: AppTopBar(
        kind: AppTopBarKind.sub,
        title: username,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            const HomeRoute().go(context);
          }
        },
      ),
      // Value-preserving switch (CLASS 2): the follow fan-out
      // invalidates this family — the rendered header/grid must survive
      // the rebuild instead of flashing to skeleton per tap (D18).
      body: switch (state) {
        AsyncValue(:final value?) => _PublicProfileBody(state: value),
        AsyncError(:final error) when isNotFound(error) => NotFoundState(
          title: l10n.profileNotFoundTitle,
          line: l10n.profileNotFound(username),
          backLabel: l10n.screenBackLabel,
          onBack: () => leaveScreen(context),
        ),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () =>
              ref.invalidate(publicProfileViewModelProvider(username)),
        ),
        _ => const ProfileHeaderSkeleton(),
      },
    );
  }
}

class _PublicProfileBody extends ConsumerWidget {
  const _PublicProfileBody({required this.state});

  final PublicProfileState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final profile = state.profile;
    // The optimistic overlay morphs the button THIS frame (D18); the
    // reconciled profile (follower count tick) lands behind it.
    final viewerFollows =
        ref.watch(followGraphControllerProvider)[profile.username] ??
        profile.viewerFollows;

    Future<void> toggleFollow() async {
      final controller = ref.read(followGraphControllerProvider.notifier);
      if (viewerFollows) {
        // MI-7: unfollow is never a blind toggle.
        final confirmed = await showUnfollowConfirmSheet(
          context,
          username: profile.username,
          image: seedMediaImageOrNull(profile.avatarUrl),
        );
        if (confirmed && context.mounted) {
          // Rollback + toast on failure (CLASS 4/MI-18).
          await runAction(
            context,
            () => controller.setFollow(profile.username, follow: false),
          );
        }
      } else {
        await runAction(
          context,
          () => controller.setFollow(profile.username, follow: true),
        );
      }
    }

    Future<void> openChat() async {
      final summary = await ref.read(conversationRepositoryProvider).create(
        <String>[profile.username],
      );
      if (context.mounted) await ChatRoute(id: summary.id).push<void>(context);
    }

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s16,
            AppSpaceTokens.s16,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: <Widget>[
                Avatar(
                  name: profile.displayName,
                  image: seedMediaImageOrNull(profile.avatarUrl),
                  size: AvatarSize.s96,
                  // B6: designer headers carry the story-ring
                  // construction; regular users render plain (MI-11 —
                  // rings mean vault only on one's OWN header).
                  ring: profile.isDesigner
                      ? AvatarRing.gradient
                      : AvatarRing.none,
                  badge: profile.verified
                      ? AvatarBadge.designerVerified
                      : AvatarBadge.none,
                ),
                const SizedBox(width: AppSpaceTokens.s16),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: <Widget>[
                      Expanded(
                        child: ProfileStatColumn(
                          value: profile.postsCount,
                          label: l10n.profilePosts,
                        ),
                      ),
                      Expanded(
                        child: ProfileStatColumn(
                          value: profile.followersCount,
                          label: l10n.profileFollowers,
                          onTap: () =>
                              FollowersRoute(username: profile.username)
                                  .push<void>(context),
                        ),
                      ),
                      Expanded(
                        child: ProfileStatColumn(
                          value: profile.followingCount,
                          label: l10n.profileFollowingLabel,
                          onTap: () =>
                              FollowingRoute(username: profile.username)
                                  .push<void>(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s12,
            AppSpaceTokens.s16,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (profile.isDesigner)
                  Text(
                    <String?>[
                      profile.displayName,
                      profile.locality,
                    ].whereType<String>().join(' · '),
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  )
                else
                  Text(
                    profile.displayName,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                if (profile.bio case final bio?) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s2),
                  Text(
                    bio,
                    style: typography.body.copyWith(color: colors.textPrimary),
                  ),
                ],
                if (!profile.isDesigner) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s4),
                  Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.lock,
                        size: 12,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: AppSpaceTokens.s4),
                      Expanded(
                        child: Text(
                          l10n.profileMeasurementsPrivate,
                          style: typography.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!profile.viewerIsSelf)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s16,
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      // Canvas 267:8539: Follow carries the gradient. MI-7:
                      // the swap cross-morphs 150ms (MorphSwap) off the
                      // optimistic overlay. Only designers can be followed.
                      if (profile.isDesigner) ...<Widget>[
                        Expanded(
                          child: MorphSwap(
                            child: Button(
                              key: ValueKey<bool>(viewerFollows),
                              label: viewerFollows
                                  ? l10n.exploreFollowing
                                  : l10n.exploreFollow,
                              kind: viewerFollows
                                  ? ButtonKind.quiet
                                  : ButtonKind.gradientPrimary,
                              expand: true,
                              onPressed: () => unawaited(toggleFollow()),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpaceTokens.s12),
                      ],
                      Expanded(
                        child: Button(
                          label: l10n.profileMessage,
                          kind: ButtonKind.quiet,
                          expand: true,
                          onPressed: () => unawaited(openChat()),
                        ),
                      ),
                    ],
                  ),
                  // The Request CTA is quiet (→ C5 over the newest post).
                  if (profile.isDesigner) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s8),
                    Button(
                      label: l10n.profileRequestOutfit,
                      kind: ButtonKind.quiet,
                      expand: true,
                      onPressed: state.posts.isEmpty
                          ? null
                          : () =>
                                RequestRoute(postId: state.posts.first.id)
                                    .push<void>(context),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (profile.isDesigner)
          SliverPadding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: AppSpaceTokens.s2,
                crossAxisSpacing: AppSpaceTokens.s2,
              ),
              delegate: SliverChildBuilderDelegate(
                childCount: state.posts.length,
                (context, index) => ProfileGridTile(post: state.posts[index]),
              ),
            ),
          ),
      ],
    );
  }
}
