import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/tabs.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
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
    this.card = false,
    super.key,
  });

  final String username;
  final FollowListKind initialKind;

  /// The centred card over the profile (a medium or expanded window): the
  /// web's Figma Followers card, drawn by the Sheet's card.
  final bool card;

  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen> {
  late FollowListKind _kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final followers = ref.watch(
      followListProvider(
        username: widget.username,
        kind: FollowListKind.followers,
      ),
    );
    final following = ref.watch(
      followListProvider(
        username: widget.username,
        kind: FollowListKind.following,
      ),
    );
    final active = _kind == FollowListKind.followers ? followers : following;

    final content = _content(context, l10n, followers, following, active);
    if (widget.card)
      return _FollowCard(username: widget.username, child: content);
    return YouInset(
      child: AppHeaderPage(
        heading: widget.username,
        backLabel: l10n.settingsBack,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            const ProfileRoute().go(context);
          }
        },
        body: content,
      ),
    );
  }

  Widget _content(
    BuildContext context,
    AppLocalizations l10n,
    AsyncValue<List<UserSummary>> followers,
    AsyncValue<List<UserSummary>> following,
    AsyncValue<List<UserSummary>> active,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppTabs(
          first: AppTabItem.text(
            l10n.followListFollowersTab(
              formatCount(followers.value?.length ?? 0),
            ),
          ),
          second: AppTabItem.text(
            l10n.followListFollowingTab(
              formatCount(following.value?.length ?? 0),
            ),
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
              rows: value,
              kind: _kind,
              card: widget.card,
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
                followListProvider(username: widget.username, kind: _kind),
              ),
            ),
            _ => LayoutBuilder(
              // Loading mirrors the loaded stream column.
              builder: (context, box) => ListView(
                padding: appScrollPadding(
                  context,
                  EdgeInsets.symmetric(
                    horizontal:
                        AppSpaceTokens.s16 +
                        (isYouWide(context)
                            ? StreamLayout.side(box.maxWidth)
                            : 0),
                    vertical: AppSpaceTokens.s16,
                  ),
                ),
                children: const <Widget>[
                  _RowSkeleton(),
                  _RowSkeleton(),
                  _RowSkeleton(),
                  _RowSkeleton(),
                ],
              ),
            ),
          },
        ),
      ],
    );
  }
}

class _FollowList extends ConsumerWidget {
  const _FollowList({
    required this.rows,
    required this.kind,
    required this.card,
  });

  final List<UserSummary> rows;
  final FollowListKind kind;
  final bool card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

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
      return UserRow(
        key: ValueKey<String>(row.username),
        username: row.username,
        meta: meta,
        image: seedMediaImageOrNull(row.avatarUrl),
        verified: row.verified,
        trailing: !row.isDesigner
            ? UserRowTrailing.none
            : follows
            ? UserRowTrailing.following
            : UserRowTrailing.follow,
        onTap: () =>
            PublicProfileRoute(username: row.username).push<void>(context),
        // Rollback + toast on failure ride runAction (CLASS 4) over
        // the controller's own overlay rollback.
        onFollow: () => unawaited(
          runAction(
            context,
            () => ref
                .read(followGraphControllerProvider.notifier)
                .setFollow(row.username, follow: true),
          ),
        ),
        onFollowingTap: () async {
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
        },
      );
    }

    final padding = card
        ? const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s8,
          )
        : appScrollPadding(
            context,
            const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
          );
    if (card || !isYouWide(context)) {
      return ListView.builder(
        padding: padding,
        itemCount: rows.length,
        itemBuilder: person,
      );
    }
    // An iPad window (C121): the people are a stream, one column at the
    // feed's card width, centred in the page.
    return LayoutBuilder(
      builder: (context, box) => ListView.builder(
        padding: padding.copyWith(
          left: StreamLayout.side(box.maxWidth),
          right: StreamLayout.side(box.maxWidth),
        ),
        itemCount: rows.length,
        itemBuilder: person,
      ),
    );
  }
}

/// The loading drawing of a [UserRow]: avatar and two lines.
class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Skeleton(kind: SkeletonKind.avatar),
          Expanded(child: Skeleton()),
        ],
      ),
    );
  }
}

/// The Followers card: a rounded surface at the Sheet card's width, the
/// username over the tabs and the list, centred over the dimmed profile.
class _FollowCard extends StatelessWidget {
  const _FollowCard({required this.username, required this.child});

  final String username;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final size = MediaQuery.sizeOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Center(
        child: GestureDetector(
          onTap: () {},
          child: ClipRRect(
            borderRadius: BorderRadius.circular(context.appRadii.xl),
            child: SizedBox(
              width: sheetCardWidth(size),
              height: size.height * 0.7,
              child: ColoredBox(
                color: colors.bgSurface,
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: <Widget>[
                      SizedBox(
                        height: 50,
                        child: Center(
                          child: Text(
                            username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.appType.heading.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
