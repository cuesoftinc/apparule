import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/person_row_skeleton.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/tabs.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// C12 — followers/following (canvas 205:7203; = B6 lists): count-titled
/// text tabs over UserRow lists with the MI-7 Follow morph (designers
/// only — regular users carry no trailing button), unfollow via the
/// confirm sheet, rows opening the C9 profile.
class FollowListScreen extends ConsumerStatefulWidget {
  const FollowListScreen({
    required this.username,
    required this.initialKind,
    super.key,
  });

  final String username;
  final FollowListKind initialKind;

  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen> {
  late FollowListKind _kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final followers = ref.watch(
      followListProvider((
        username: widget.username,
        kind: FollowListKind.followers,
      )),
    );
    final following = ref.watch(
      followListProvider((
        username: widget.username,
        kind: FollowListKind.following,
      )),
    );
    final active = _kind == FollowListKind.followers ? followers : following;
    // The tabs count everyone, not the pages loaded so far.
    final profile = ref
        .watch(publicProfileViewModelProvider(widget.username))
        .value;
    final followersCount =
        profile?.followersCount ?? followers.value?.items.length ?? 0;
    final followingCount =
        profile?.followingCount ?? following.value?.items.length ?? 0;

    return YouInset(
      child: AppScreen(
        surface: true,
        heading: widget.username,
        backLabel: l10n.settingsBack,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            const ProfileRoute().go(context);
          }
        },
        body: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppTabs(
                first: AppTabItem.text(
                  l10n.followListFollowersTab(formatCount(followersCount)),
                ),
                second: AppTabItem.text(
                  l10n.followListFollowingTab(formatCount(followingCount)),
                ),
                active: _kind == FollowListKind.followers
                    ? AppTabsActive.first
                    : AppTabsActive.second,
                onSelect: (tab) => setState(
                  () => _kind = tab == AppTabsActive.first
                      ? FollowListKind.followers
                      : FollowListKind.following,
                ),
              ),
              Expanded(
                // Value-preserving switch (CLASS 2): the follow fan-out
                // re-derives the whole family — the rendered rows must
                // survive it instead of dropping to the skeleton per tap
                // (D19).
                child: switch (active) {
                  AsyncValue(:final value?) => _FollowList(
                    pages: value,
                    username: widget.username,
                    kind: _kind,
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
                      followListProvider((
                        username: widget.username,
                        kind: _kind,
                      )),
                    ),
                  ),
                  _ => const _PeopleSkeleton(),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FollowList extends ConsumerWidget {
  const _FollowList({
    required this.pages,
    required this.username,
    required this.kind,
  });

  final PagedState<UserSummary> pages;
  final String username;
  final FollowListKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final rows = pages.items;
    final notifier = followListProvider((
      username: username,
      kind: kind,
    )).notifier;

    if (rows.isEmpty) {
      return EmptyStateBody(
        kind: kind == FollowListKind.followers
            ? EmptyStateKind.followers
            : EmptyStateKind.following,
      );
    }

    // The viewer's optimistic follow overlay — a tap morphs its row THIS
    // frame (`overlay[username] ?? serverValue`, D19), the reconciled
    // graph lands behind it.
    final overlay = ref.watch(followGraphControllerProvider);
    Widget person(BuildContext context, int index) {
      final row = rows[index];
      final follows = overlay[row.username] ?? row.viewerFollows;
      // Canvas 205:7203 meta line: display name, designers suffixed.
      final meta = row.isDesigner
          ? l10n.followListDesignerMeta(row.displayName)
          : row.displayName;
      return PersonRow(
        key: ValueKey<String>(row.username),
        name: row.username,
        meta: meta,
        image: seedMediaImageOrNull(row.avatarUrl),
        verified: row.verified,
        followLabel: l10n.exploreFollow,
        followingLabel: l10n.exploreFollowing,
        following: row.isDesigner ? follows : null,
        onPressed: () =>
            PublicProfileRoute(username: row.username).push<void>(context),
        // Rollback + toast on failure ride runAction (CLASS 4) over
        // the controller's own overlay rollback.
        onFollowTap: follows
            ? () async {
                final confirmed = await showUnfollowConfirmSheet(
                  context,
                  username: row.username,
                  image: seedMediaImageOrNull(row.avatarUrl),
                );
                if (confirmed && context.mounted) {
                  await runAction(
                    context,
                    () => ref
                        .read(followGraphControllerProvider.notifier)
                        .setFollow(row.username, follow: false),
                  );
                }
              }
            : () => unawaited(
                runAction(
                  context,
                  () => ref
                      .read(followGraphControllerProvider.notifier)
                      .setFollow(row.username, follow: true),
                ),
              ),
      );
    }

    const padding = EdgeInsets.symmetric(vertical: AppSpaceTokens.s8);
    Future<void> refresh() => runAction(context, ref.read(notifier).refresh);
    void loadMore() => unawaited(ref.read(notifier).loadMore());
    void retry() => unawaited(ref.read(notifier).retry());
    if (!isYouWide(context)) {
      return PagedListView<UserSummary>(
        state: pages,
        padding: padding,
        onRefresh: refresh,
        onLoadMore: loadMore,
        onRetry: retry,
        skeleton: const PersonRowSkeleton(),
        itemBuilder: (context, row, index) => person(context, index),
      );
    }
    // An iPad window (C84): the people in columns of at least 340, so a
    // row's Follow stays beside the name it belongs to instead of the far
    // edge of the window; one column where only one fits.
    return LayoutBuilder(
      builder: (context, box) {
        final columns = YouMetrics.columnsFor(
          box.maxWidth,
          min: YouMetrics.scaledMin(context, 340),
        );
        final lines = PagedState<int>(
          items: List<int>.generate((rows.length / columns).ceil(), (i) => i),
          nextCursor: pages.nextCursor,
          loadingMore: pages.loadingMore,
          loadMoreError: pages.loadMoreError,
        );
        return PagedListView<int>(
          state: lines,
          padding: padding,
          onRefresh: refresh,
          onLoadMore: loadMore,
          onRetry: retry,
          skeleton: _PeopleSkeletonLine(columns: columns),
          itemBuilder: (context, line, index) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s24,
            children: <Widget>[
              for (var k = 0; k < columns; k++)
                Expanded(
                  child: line * columns + k < rows.length
                      ? person(context, line * columns + k)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One line of the iPad columns of people, each a [PersonRowSkeleton].
class _PeopleSkeletonLine extends StatelessWidget {
  const _PeopleSkeletonLine({required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppSpaceTokens.s24,
    children: <Widget>[
      for (var k = 0; k < columns; k++)
        const Expanded(child: PersonRowSkeleton()),
    ],
  );
}

/// The list before its first page: people rows in the loaded list's own
/// padding and columns, as many as fill the screen.
class _PeopleSkeleton extends StatelessWidget {
  const _PeopleSkeleton();

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(vertical: AppSpaceTokens.s8);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = isYouWide(context)
            ? YouMetrics.columnsFor(
                box.maxWidth,
                min: YouMetrics.scaledMin(context, 340),
              )
            : 1;
        return ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: appScrollPadding(context, padding),
          itemBuilder: (context, index) => columns == 1
              ? const PersonRowSkeleton()
              : _PeopleSkeletonLine(columns: columns),
        );
      },
    );
  }
}
