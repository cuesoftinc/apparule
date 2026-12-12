import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/role_badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/review_sheets.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Another account's profile (Figma `Profile · Designer Looks` and Tagged):
/// back, the @handle, a more menu; the ringed avatar, counts, name, bio, the
/// designer line (city, Made to Measure, lead time), Follow beside Message;
/// then the Looks, Reels, Reposts and Tagged tabs. A shopper has nothing to
/// follow, so Message stands alone. The Follow button morphs with the unfollow
/// confirm (MI-7).
class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen({required this.username, super.key});

  final String username;

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  ProfileTab _tab = ProfileTab.looks;

  // A blocked profile reads as unavailable both ways, so the screen leaves,
  // whether the block came straight from the menu or after a report.
  Future<void> _report(PublicProfile profile) async {
    final blocked = await showReportSheet(
      context,
      ReportSubject(ReportSubjectKind.account, profile.username),
      blockName: profile.displayName,
      blockLocation: profile.locality,
      blockImage: seedMediaImageOrNull(profile.avatarUrl),
    );
    if (blocked && mounted) leaveScreen(context);
  }

  Future<void> _block(PublicProfile profile) async {
    final blocked = await showBlockSheet(
      context,
      profile.username,
      displayName: profile.displayName,
      location: profile.locality,
      image: seedMediaImageOrNull(profile.avatarUrl),
    );
    if (blocked && mounted) leaveScreen(context);
  }

  @override
  Widget build(BuildContext context) {
    // A tab the deployment does not run falls back to Looks.
    final tab =
        ref.watch(profileTabsForProvider(widget.username)).contains(_tab)
        ? _tab
        : ProfileTab.looks;
    final l10n = context.l10n;
    final state = ref.watch(publicProfileViewModelProvider(widget.username));
    final viewer = ref.watch(signedInViewerProvider).value;
    final profile = state.value;
    final looks = ref
        .watch(
          profileTilesProvider((
            username: widget.username,
            tab: ProfileTab.looks,
          )),
        )
        .value
        ?.items;

    final appHeader = AppHeader(
      style: AppHeaderStyle.profile,
      title: '@${widget.username}',
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const HomeRoute().go(context);
        }
      },
      trailing: profile == null
          ? null
          : ProfileMoreButton(
              title: '@${profile.username}',
              entries: <ProfileMenuEntry>[
                ProfileMenuEntry(
                  AppIcons.share,
                  context.l10n.miscShareProfile,
                  () => unawaited(shareProfile(context, profile.username)),
                ),
                if (profile.isDesigner && (looks?.isNotEmpty ?? false))
                  ProfileMenuEntry(
                    AppIcons.tryOn,
                    l10n.profileRequestOutfit,
                    () => whenMeasured(
                      context,
                      ref,
                      () => unawaited(
                        RequestRoute(postId: looks!.first.id).push<void>(
                          context,
                        ),
                      ),
                    ),
                  ),
                if (profile.pressVerified &&
                    ref.capabilityOn(Capability.pressBuyers))
                  ProfileMenuEntry(
                    AppIcons.megaphone,
                    l10n.pressProfileTitle,
                    () => unawaited(
                      PressProfileRoute(
                        username: profile.username,
                      ).push<void>(context),
                    ),
                  ),
                if (profile.isDesigner)
                  ProfileMenuEntry(
                    AppIcons.image,
                    l10n.pressKitTitle,
                    () => unawaited(
                      DesignerPressKitRoute(
                        username: profile.username,
                      ).push<void>(context),
                    ),
                  ),
                if (profile.isDesigner &&
                    !profile.viewerIsSelf &&
                    (ref.watch(myRolesProvider).value?.contains(buyerRole) ??
                        false))
                  ProfileMenuEntry(
                    AppIcons.bag,
                    l10n.wholesaleTitle,
                    () => unawaited(
                      WholesaleRoute(
                        username: profile.username,
                      ).push<void>(context),
                    ),
                  ),
                if (!profile.viewerIsSelf) ...<ProfileMenuEntry>[
                  ProfileMenuEntry(
                    AppIcons.flag,
                    l10n.reportSheetTitleProfile,
                    () => unawaited(_report(profile)),
                  ),
                  ProfileMenuEntry(
                    AppIcons.block,
                    l10n.blockSheetAction('@${profile.username}'),
                    () => unawaited(_block(profile)),
                    destructive: true,
                  ),
                ],
              ],
            ),
    );
    final value = state.value;
    if (context.windowClass.isExpanded &&
        (value != null || (state.isLoading && !state.hasError))) {
      return Scaffold(
        backgroundColor: context.appColors.bgSurface,
        body: value == null
            ? ProfilePanes(
                header: appHeader,
                block: null,
                tabs: ProfileTabs(selected: _tab, onSelect: (_) {}),
                grid: null,
              )
            : _PublicBody(
                profile: value,
                tab: _tab,
                onTab: (tab) => setState(() => _tab = tab),
                header: appHeader,
              ),
      );
    }

    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      extendBody: !context.windowClass.hasRail,
      // From medium up the side rail replaces the bottom bar.
      bottomNavigationBar: context.windowClass.hasRail
          ? null
          : ProfileShellBar(
              youImage: seedMediaImageOrNull(viewer?.avatarUrl),
              youName: viewer?.displayName ?? context.l10n.reviewByYou,
            ),
      body: SafeArea(
        bottom: false,
        child: YouInset(
          child: Column(
            children: <Widget>[
              appHeader,
              // Value-preserving switch: the follow fan-out invalidates this
              // family, so the drawn header and grid survive the rebuild
              // instead of flashing to skeleton per tap (D18).
              Expanded(
                child: switch (state) {
                  AsyncValue(:final value?) => _PublicBody(
                    profile: value,
                    tab: tab,
                    onTab: (tab) => setState(() => _tab = tab),
                  ),
                  AsyncError(:final error)
                      when isNotFound(error) || isNoAccess(error) =>
                    NotFoundState(
                      kind: EmptyStateKind.profileUnavailable,
                      onBack: () => leaveScreen(context),
                    ),
                  AsyncError() => YouLoadFailed(
                    message: l10n.screenLoadFailed,
                    retryLabel: l10n.screenRetry,
                    onRetry: () => ref.invalidate(
                      publicProfileViewModelProvider(widget.username),
                    ),
                  ),
                  _ => const ProfileHeaderSkeleton(),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PublicBody extends ConsumerWidget {
  const _PublicBody({
    required this.profile,
    required this.tab,
    required this.onTab,
    this.header,
  });

  final PublicProfile profile;
  final ProfileTab tab;
  final ValueChanged<ProfileTab> onTab;

  /// The bar of the expanded window's panes; null lays the phone page.
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final lookTiles = ref
        .watch(
          profileTilesProvider((
            username: profile.username,
            tab: ProfileTab.looks,
          )),
        )
        .value
        ?.items;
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

    final meta = profile.isDesigner
        ? <String?>[
            profile.locality,
            context.l10n.feedMadeToMeasure,
            if (shortestTurnaround(lookTiles ?? const <ProfileTileData>[])
                case final days?)
              context.l10n.tryOnReadyIn(days),
          ].whereType<String>().join(' · ')
        : profile.locality;

    // The ring is the designer's (Figma); a tap opens the story when one is up.
    final hasStory =
        (ref.watch(homeStoryTrayProvider).value ?? const <StoryTrayEntry>[])
            .any((e) => e.username == profile.username);
    final profileHeader = ProfileHeader(
      kind: ProfileHeaderKind.designer,
      layout: this.header != null
          ? ProfileHeaderLayout.phone
          : profileHeaderLayout(context),
      name: profile.displayName,
      nameMarks: profile.pressVerified || profile.buyerVerified
          ? RoleVerifiedMarks(
              pressVerified: profile.pressVerified,
              buyerVerified: profile.buyerVerified,
              onPressedPress: () => unawaited(
                PressProfileRoute(
                  username: profile.username,
                ).push<void>(context),
              ),
            )
          : null,
      image: seedMediaImageOrNull(profile.avatarUrl),
      bio: profile.bio,
      meta: meta,
      metaIcon: AppIcons.mapPin,
      hasStory: hasStory,
      onAvatar: hasStory
          ? () => unawaited(
              StoryViewerRoute(username: profile.username).push<void>(context),
            )
          : null,
      following: viewerFollows,
      loading:
          tab != ProfileTab.shop &&
          ref
              .watch(
                profileTilesProvider((username: profile.username, tab: tab)),
              )
              .isLoading,
      stats: <ProfileStat>[
        ProfileStat(
          figure: formatCount(profile.postsCount),
          label: context.l10n.discoverChipLooks,
        ),
        ProfileStat(
          figure: formatCount(profile.followersCount),
          label: context.l10n.storyAudienceFollowers,
          onPressed: () =>
              FollowersRoute(username: profile.username).push<void>(context),
        ),
        ProfileStat(
          figure: formatCount(profile.followingCount),
          label: context.l10n.exploreFollowing,
          onPressed: () =>
              FollowingRoute(username: profile.username).push<void>(context),
        ),
      ],
      primaryLabel: profile.isDesigner && !profile.viewerIsSelf
          ? (viewerFollows ? l10n.exploreFollowing : l10n.exploreFollow)
          : null,
      onPrimary: () => unawaited(toggleFollow()),
      secondaryLabel: l10n.profileMessage,
      onSecondary: profile.viewerIsSelf ? null : () => unawaited(openChat()),
    );
    final tabs = ProfileTabs(
      selected: tab,
      onSelect: onTab,
      tabs: ref.watch(profileTabsForProvider(profile.username)),
    );
    final grid = ProfileTabSliver(
      username: profile.username,
      tab: tab,
      own: false,
      shopperLooksAreSaved: false,
      isPrivate: profile.isPrivate,
    );
    // A designer's rating sits under the header: the average, the stars and
    // the count, which open the reviews.
    final block = profile.isDesigner
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              profileHeader,
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                ),
                child: ReviewsEntry(
                  scope: DesignerReviews(profile.username),
                  designerName: profile.username,
                ),
              ),
            ],
          )
        : profileHeader;
    Future<void> refresh() => runAction(
      context,
      () => refreshProfileTab(
        ref,
        profile.username,
        tab,
        header: () async {
          final header = publicProfileViewModelProvider(profile.username);
          ref.invalidate(header);
          await ref.read(header.future);
        },
        headerRereadsLooks: false,
      ),
    );
    final nearEnd = profileTabNearEnd(ref, profile.username, tab);
    final header = this.header;
    if (header != null) {
      return ProfilePanes(
        header: header,
        block: block,
        tabs: tabs,
        grid: grid,
        onRefresh: refresh,
        onNearEnd: nearEnd,
      );
    }
    return AppRefreshScrollView(
      screenInsets: false,
      onRefresh: refresh,
      onNearEnd: nearEnd,
      slivers: <Widget>[
        SliverToBoxAdapter(child: block),
        SliverToBoxAdapter(child: tabs),
        grid,
      ],
    );
  }
}
