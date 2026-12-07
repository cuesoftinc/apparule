import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/sample_media.dart';
import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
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

  Future<void> _report(PublicProfile profile) => showReportSheet(
    context,
    ReportSubject(ReportSubjectKind.account, profile.username),
    blockName: profile.displayName,
    blockLocation: profile.locality,
    blockImage: seedMediaImageOrNull(profile.avatarUrl),
  );

  // A blocked profile reads as unavailable both ways, so the screen leaves.
  Future<void> _block(PublicProfile profile) async {
    final blocked = await showBlockSheet(
      context,
      profile.username,
      displayName: profile.displayName,
      location: profile.locality,
      image: seedMediaImageOrNull(profile.avatarUrl),
    );
    if (!blocked || !mounted) return;
    ref.invalidate(blockedAccountsProvider);
    showAppToast(
      context,
      context.l10n.blockedToast('@${profile.username}'),
      kind: ToastKind.success,
    );
    leaveScreen(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(publicProfileViewModelProvider(widget.username));
    final persona = ref.watch(viewerPersonaProvider);
    final profile = state.value?.profile;

    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      extendBody:
          AppPlatform.resolve(context).isIos && !context.windowClass.hasRail,
      // From medium up the side rail replaces the bottom bar.
      bottomNavigationBar: context.windowClass.hasRail
          ? null
          : ProfileShellBar(
              youImage: sampleAvatar(persona.username),
              youName: persona.person.displayName,
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppHeader(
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
                          'Share Profile',
                          () => unawaited(
                            shareProfile(context, profile.username),
                          ),
                        ),
                        if (profile.isDesigner &&
                            (state.value?.posts.isNotEmpty ?? false))
                          ProfileMenuEntry(
                            AppIcons.tryOn,
                            l10n.profileRequestOutfit,
                            () => RequestRoute(
                              postId: state.value!.posts.first.id,
                            ).push<void>(context),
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
            ),
            // Value-preserving switch: the follow fan-out invalidates this
            // family, so the drawn header and grid survive the rebuild
            // instead of flashing to skeleton per tap (D18).
            Expanded(
              child: switch (state) {
                AsyncValue(:final value?) => _PublicBody(
                  state: value,
                  tab: _tab,
                  onTab: (tab) => setState(() => _tab = tab),
                ),
                AsyncError(:final error)
                    when isNotFound(error) || isNoAccess(error) =>
                  NotFoundState(
                    kind: EmptyStateKind.profileUnavailable,
                    onBack: () => leaveScreen(context),
                  ),
                AsyncError() => AppLoadFailed(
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
    );
  }
}

class _PublicBody extends ConsumerWidget {
  const _PublicBody({
    required this.state,
    required this.tab,
    required this.onTab,
  });

  final PublicProfileState state;
  final ProfileTab tab;
  final ValueChanged<ProfileTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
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
            'Made to Measure',
            if (state.leadDays case final days?) 'Ready in $days days',
          ].whereType<String>().join(' · ')
        : profile.locality;

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: ProfileHeader(
            kind: ProfileHeaderKind.designer,
            name: profile.displayName,
            image: seedMediaImageOrNull(profile.avatarUrl),
            bio: profile.bio,
            meta: meta,
            metaIcon: profile.isDesigner ? AppIcons.link : AppIcons.mapPin,
            hasStory: profile.isDesigner,
            following: viewerFollows,
            loading:
                tab != ProfileTab.looks &&
                ref
                    .watch(
                      profileTilesProvider((
                        username: profile.username,
                        tab: tab,
                      )),
                    )
                    .isLoading,
            stats: <ProfileStat>[
              ProfileStat(
                figure: formatCount(profile.postsCount),
                label: 'Looks',
              ),
              ProfileStat(
                figure: formatCount(profile.followersCount),
                label: 'Followers',
                onPressed: () => FollowersRoute(
                  username: profile.username,
                ).push<void>(context),
              ),
              ProfileStat(
                figure: formatCount(profile.followingCount),
                label: 'Following',
                onPressed: () => FollowingRoute(
                  username: profile.username,
                ).push<void>(context),
              ),
            ],
            primaryLabel: profile.isDesigner && !profile.viewerIsSelf
                ? (viewerFollows ? l10n.exploreFollowing : l10n.exploreFollow)
                : null,
            onPrimary: () => unawaited(toggleFollow()),
            secondaryLabel: l10n.profileMessage,
            onSecondary: profile.viewerIsSelf
                ? null
                : () => unawaited(openChat()),
          ),
        ),
        SliverToBoxAdapter(
          child: ProfileTabs(selected: tab, onSelect: onTab),
        ),
        ProfileTabSliver(
          username: profile.username,
          tab: tab,
          looks: state.posts,
          own: false,
          shopperLooksAreSaved: false,
          isPrivate: profile.isPrivate,
        ),
      ],
    );
  }
}
