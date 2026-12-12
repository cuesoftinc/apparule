import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The You tab: the signed-in account's own profile (Figma `Profile · Own
/// Looks`, Reels, Tagged). A plus for Create, the @handle, a more menu; the
/// avatar with its add badge, counts, name, bio and Edit Profile beside
/// Share Profile; then the Looks, Reels, Reposts and Tagged tabs.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  ProfileTab _tab = ProfileTab.looks;

  @override
  Widget build(BuildContext context) {
    // A tab the deployment does not run falls back to Looks.
    final tab =
        ref
            .watch(
              profileTabsForProvider(
                ref.watch(profileViewModelProvider).value?.profile.username ??
                    '',
              ),
            )
            .contains(_tab)
        ? _tab
        : ProfileTab.looks;
    final l10n = context.l10n;
    final colors = context.appColors;
    final state = ref.watch(profileViewModelProvider);
    final own = state.value;
    final hostAccess = ref.watch(hostAccessProvider);
    final viewer = ref.watch(signedInViewerProvider).value;

    final appHeader = AppHeader(
      style: AppHeaderStyle.profile,
      leading: Builder(
        builder: (trigger) => AppIconButton(
          icon: AppIcons.plus,
          style: AppIconButtonStyle.bare,
          semanticLabel: l10n.homeCreateLabel,
          onPressed: () =>
              unawaited(showCreateChooser(context, anchor: trigger)),
        ),
      ),
      center: own == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: UserText(
                    '@${own.profile.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.appType.barTitle.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
      trailing: ProfileMoreButton(
        title: context.l10n.copy070,
        entries: <ProfileMenuEntry>[
          ProfileMenuEntry(
            AppIcons.ruler,
            l10n.profileMeasurementVault,
            () => const VaultRoute().push<void>(context),
          ),
          ProfileMenuEntry(
            AppIcons.bell,
            l10n.profileNotifications,
            () => const NotificationsRoute().push<void>(context),
          ),
          ProfileMenuEntry(
            AppIcons.bag,
            l10n.tabOrders,
            () => unawaited(const OrdersRoute().push<void>(context)),
          ),
          ProfileMenuEntry(
            AppIcons.calendarDays,
            l10n.organiserEventsTitle,
            () => unawaited(const EventsRoute().push<void>(context)),
          ),
          ProfileMenuEntry(
            AppIcons.ticket,
            l10n.ticketMineTitle,
            () => unawaited(const TicketsRoute().push<void>(context)),
          ),
          if (hostAccess != null && hostAccess.events)
            ProfileMenuEntry(
              AppIcons.calendarPlus,
              l10n.organiserMyEventsTitle,
              () => unawaited(const MyEventsRoute().push<void>(context)),
            ),
          if (viewer?.isDesigner ?? false)
            ProfileMenuEntry(
              AppIcons.mail,
              l10n.inviteInboxTitle,
              () =>
                  unawaited(const EventInviteInboxRoute().push<void>(context)),
            ),
          ProfileMenuEntry(
            AppIcons.users,
            l10n.modelsTitle,
            () => unawaited(const ModelsRoute().push<void>(context)),
          ),
          ProfileMenuEntry(
            AppIcons.clock,
            l10n.bookingInboxTitle,
            () => unawaited(const BookingsRoute().push<void>(context)),
          ),
          ProfileMenuEntry(
            AppIcons.settings,
            l10n.settingsTitle,
            () => const SettingsRoute().push<void>(context),
          ),
        ],
      ),
    );
    if (context.windowClass.isExpanded && (own != null || state.isLoading)) {
      return Scaffold(
        backgroundColor: colors.bgSurface,
        body: _OwnPanes(
          state: own,
          tab: tab,
          header: appHeader,
          onTab: (tab) => setState(() => _tab = tab),
        ),
      );
    }
    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: SafeArea(
        bottom: false,
        child: YouInset(
          child: TopBarHost(
            ground: colors.bgSurface,
            hides: context.windowClass.isCompact,
            bar: appHeader,
            body: switch (state) {
              // Value-preserving: a re-read of the header keeps the page.
              AsyncValue(:final value?) => _OwnBody(
                state: value,
                tab: tab,
                onTab: (tab) => setState(() => _tab = tab),
              ),
              AsyncData() => BelowTopBar(
                child: Center(child: Text(l10n.profileSignedOut)),
              ),
              AsyncError(:final error)
                  when isNotFound(error) || isNoAccess(error) =>
                BelowTopBar(
                  child: NotFoundState(
                    kind: EmptyStateKind.profileUnavailable,
                    onBack: () => leaveScreen(context),
                  ),
                ),
              AsyncError() => BelowTopBar(
                child: YouLoadFailed(
                  picture: YouStatePictures.looks,
                  message: l10n.screenLoadFailed,
                  retryLabel: l10n.screenRetry,
                  onRetry: () => ref.invalidate(profileViewModelProvider),
                ),
              ),
              _ => const BelowTopBar(
                child: ProfileHeaderSkeleton(shortcuts: true),
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _OwnBody extends ConsumerWidget {
  const _OwnBody({required this.state, required this.tab, required this.onTab});

  final OwnProfileState state;
  final ProfileTab tab;
  final ValueChanged<ProfileTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = state.profile;
    final l10n = context.l10n;
    final banner = _underReviewBanner(context, ref);
    // Three escrow-timeout strikes in 90 days hold the designer's posts from
    // new requests until staff clear it.
    final paused =
        state.designerEnabled &&
        ref.watch(designerStatusProvider).value?.pausedAt != null;
    return AppRefreshScrollView(
      screenInsets: false,
      onRefresh: () => _refresh(context, ref, profile.username, tab),
      onNearEnd: profileTabNearEnd(ref, profile.username, tab),
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        ),
        if (paused)
          SliverToBoxAdapter(
            child: AppBannerRow(
              title: l10n.pausedBannerTitle,
              message: l10n.pausedBannerLine,
              icon: AppIcons.alertCircle,
              tone: BannerTone.warn,
            ),
          ),
        if (banner != null) SliverToBoxAdapter(child: banner),
        SliverToBoxAdapter(
          child: _ownHeader(context, ref, state, profileHeaderLayout(context)),
        ),
        SliverToBoxAdapter(
          child: YouShortcuts(
            designer: state.designerEnabled,
            onSaved: () => onTab(ProfileTab.looks),
          ),
        ),
        SliverToBoxAdapter(
          child: ProfileTabs(
            selected: tab,
            onSelect: onTab,
            tabs: ref.watch(profileTabsForProvider(profile.username)),
          ),
        ),
        ProfileTabSliver(
          username: profile.username,
          tab: tab,
          own: true,
          shopperLooksAreSaved: !state.designerEnabled,
          aboveTabBar: true,
        ),
      ],
    );
  }
}

/// The own profile on an expanded window: the header and the bio on the left,
/// the tabs over the looks grid on the right.
class _OwnPanes extends ConsumerWidget {
  const _OwnPanes({
    required this.state,
    required this.tab,
    required this.header,
    required this.onTab,
  });

  /// Null while the profile loads: both panes draw their skeletons.
  final OwnProfileState? state;
  final ProfileTab tab;
  final Widget header;
  final ValueChanged<ProfileTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = state;
    return ProfilePanes(
      shortcuts: true,
      header: header,
      banner: _underReviewBanner(context, ref),
      block: own == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _ownHeader(context, ref, own, ProfileHeaderLayout.phone),
                YouShortcuts(
                  designer: own.designerEnabled,
                  onSaved: () => onTab(ProfileTab.looks),
                ),
              ],
            ),
      tabs: ProfileTabs(
        selected: tab,
        onSelect: onTab,
        tabs: ref.watch(profileTabsForProvider(own?.profile.username ?? '')),
      ),
      onRefresh: own == null
          ? null
          : () => _refresh(context, ref, own.profile.username, tab),
      onNearEnd: own == null
          ? null
          : profileTabNearEnd(ref, own.profile.username, tab),
      grid: own == null
          ? null
          : ProfileTabSliver(
              username: own.profile.username,
              tab: tab,
              own: true,
              shopperLooksAreSaved: !own.designerEnabled,
            ),
    );
  }
}

/// Pull to refresh of the own profile: the header and counts read again, and
/// so does the grid of the tab on screen.
Future<void> _refresh(
  BuildContext context,
  WidgetRef ref,
  String username,
  ProfileTab tab,
) => runAction(
  context,
  () => refreshProfileTab(
    ref,
    username,
    tab,
    header: () async {
      ref.invalidate(profileViewModelProvider);
      await ref.read(profileViewModelProvider.future);
    },
    headerRereadsLooks: true,
  ),
);

/// The warning row for items held back for a person to check: it opens the
/// first. Null when none is held.
Widget? _underReviewBanner(BuildContext context, WidgetRef ref) {
  final held = ref.watch(underReviewListProvider).value;
  if (held == null || held.isEmpty) return null;
  final l10n = context.l10n;
  return AppBannerRow(
    title: held.first.story
        ? l10n.safetyReviewBannerStory
        : l10n.safetyReviewBannerPost,
    message: l10n.safetyReviewBannerBody,
    icon: AppIcons.alertCircle,
    tone: BannerTone.warn,
    actionLabel: l10n.safetyReviewSeeDetails,
    onAction: () =>
        unawaited(UnderReviewRoute(id: held.first.id).push<void>(context)),
  );
}

Widget _ownHeader(
  BuildContext context,
  WidgetRef ref,
  OwnProfileState state,
  ProfileHeaderLayout layout,
) {
  final profile = state.profile;
  // The avatar's plus agrees with Home's Your Story: only where a story can
  // be made; otherwise it opens the story that is up, if one is.
  final addStory = ref.capabilityAllows(Capability.uploadsImages);
  final storyUp = !addStory && (ref.watch(ownStoryUpProvider).value ?? false);
  // A designer's count is the server's; a shopper's Looks are the saved looks,
  // counted as far as they are loaded.
  final looks = state.designerEnabled
      ? state.postsCount
      : ref
                .watch(
                  profileTilesProvider((
                    username: profile.username,
                    tab: ProfileTab.looks,
                  )),
                )
                .value
                ?.items
                .length ??
            0;
  return ProfileHeader(
    kind: ProfileHeaderKind.own,
    layout: layout,
    name: profile.displayName,
    image: seedMediaImageOrNull(profile.avatarUrl),
    bio: profile.bio,
    stats: <ProfileStat>[
      ProfileStat(
        figure: formatCount(looks),
        label: context.l10n.discoverChipLooks,
      ),
      ProfileStat(
        figure: formatCount(state.followersCount),
        label: context.l10n.storyAudienceFollowers,
        onPressed: () =>
            FollowersRoute(username: profile.username).push<void>(context),
      ),
      ProfileStat(
        figure: formatCount(state.followingCount),
        label: context.l10n.exploreFollowing,
        onPressed: () =>
            FollowingRoute(username: profile.username).push<void>(context),
      ),
    ],
    addStory: addStory,
    onAvatar: addStory
        ? () => const StoryCreatorRoute().push<void>(context)
        : storyUp
        ? () => const OwnStoryRoute().push<void>(context)
        : null,
    primaryLabel: context.l10n.profileEditProfile,
    onPrimary: () => const EditProfileRoute().push<void>(context),
    secondaryLabel: context.l10n.miscShareProfile,
    onSecondary: () => unawaited(shareProfile(context, profile.username)),
  );
}
