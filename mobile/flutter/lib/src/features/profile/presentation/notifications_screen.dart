import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/grounded_stream.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/notification_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notification_route.dart';
import 'package:apparule/src/features/profile/presentation/notifications_split.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The notifications list (Figma `Notifications`, 563:33585): New over
/// Earlier, one `Notification Row` each. Opening the screen marks everything
/// read in the repository, so the state persists to the next visit and clears
/// the Orders-tab badge; this visit's snapshot keeps its unread dots.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({
    this.inPanes = false,
    this.alone = false,
    super.key,
  });

  /// The list pane of the iPad panes: a post row opens beside the list
  /// instead of pushing, and the list's back goes home.
  final bool inPanes;

  /// The list drawn alone across the iPad region with no post to open
  /// beside it (Empty, Error): its header runs the width, the state is
  /// centred below.
  final bool alone;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _markedRead = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.inPanes && !widget.alone && hasPanes(context)) {
      return const NotificationsSplit();
    }
    final l10n = context.l10n;
    final state = ref.watch(notificationsViewModelProvider);

    // Mark read once the list has loaded; the loaded snapshot keeps its
    // unread dots, the repository (and tab badge) flip immediately.
    if (!_markedRead && state.hasValue) {
      _markedRead = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          ref.read(notificationsViewModelProvider.notifier).markAllRead(),
        );
      });
    }

    final page = AppScreen(
      surface: true,
      heading: l10n.notificationsTitle,
      backLabel: l10n.settingsBack,
      // Notifications is a rail tab: with a rail its root draws no Back.
      onBack: widget.inPanes || widget.alone || context.windowClass.hasRail
          ? null
          : () {
              if (context.canPop()) {
                context.pop();
              } else {
                const HomeRoute().go(context);
              }
            },
      body: switch (state) {
        AsyncData(:final value) => _NotificationsBody(
          notifications: value,
          inPanes: widget.inPanes,
        ),
        AsyncError() => Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: tabBarClearance(context)),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.notificationsLoadFailedTitle,
              body: l10n.notificationsLoadFailedBody,
              actionLabel: l10n.notificationsLoadFailedRetry,
              onAction: () => ref.invalidate(notificationsViewModelProvider),
            ),
          ),
        ),
        _ => const _NotificationsSkeleton(),
      },
    );
    // One column at the stream width on a medium window; the panes and the
    // alone list draw their own widths.
    if (widget.inPanes || widget.alone) return page;
    return GroundedStream(ground: context.appColors.bgSurface, child: page);
  }
}

/// The list before its first page: the "New" head over three rows, the
/// "Earlier" head, then rows to the foot of the screen, in the loaded list's
/// scroll padding.
class _NotificationsSkeleton extends StatelessWidget {
  const _NotificationsSkeleton();

  static const int _fresh = 3;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(context, EdgeInsets.zero),
      itemBuilder: (context, index) {
        if (index == 0 || index == _fresh + 2) {
          return AppFlatSkeletonItem.head().build(context);
        }
        if (index == _fresh + 1) {
          return const SizedBox(height: AppLayoutTokens.blockGap);
        }
        return const NotificationRowSkeleton();
      },
    );
  }
}

class _NotificationsBody extends ConsumerWidget {
  const _NotificationsBody({
    required this.notifications,
    required this.inPanes,
  });

  final PagedState<AppNotification> notifications;
  final bool inPanes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final repository = ref.read(notificationRepositoryProvider);
    final ordersFailed =
        repository is NotificationOrdersStatus &&
        (repository as NotificationOrdersStatus).orderUpdatesFailed;
    if (notifications.items.isEmpty && !ordersFailed) {
      return const EmptyStateBody(
        kind: EmptyStateKind.notifications,
        aboveTabBar: true,
      );
    }

    final now = ref.watch(clockProvider)();
    // The body outlives a dismissed row, so its context carries the failure
    // toast and the reload that puts the row back.
    void clear(String id) => unawaited(
      runAction(
        context,
        () => ref.read(notificationsViewModelProvider.notifier).clear(id),
        rollback: () => ref.invalidate(notificationsViewModelProvider),
      ),
    );
    final model = ref.read(notificationsViewModelProvider.notifier);
    final fresh = <AppNotification>[
      for (final n in notifications.items)
        if (n.unread) n,
    ];
    final earlier = <AppNotification>[
      for (final n in notifications.items)
        if (!n.unread) n,
    ];
    final more =
        notifications.hasMore &&
        !notifications.loadingMore &&
        notifications.loadMoreError == null;
    return AppRefreshScrollView(
      onRefresh: () => runAction(context, model.refresh),
      onNearEnd: more ? () => unawaited(model.loadMore()) : null,
      slivers: <Widget>[
        SliverList(
          delegate: SliverChildListDelegate(<Widget>[
            if (ordersFailed)
              AppBannerRow(
                title: l10n.notificationsOrdersFailedTitle,
                message: l10n.notificationsOrdersFailedBody,
                icon: AppIcons.alertCircle,
                tone: BannerTone.error,
              ),
            if (fresh.isNotEmpty) ...<Widget>[
              AppSectionHead(l10n.notificationsNew),
              for (final n in fresh)
                _NotificationRow(
                  notification: n,
                  now: now,
                  inPanes: inPanes,
                  onClear: clear,
                ),
            ],
            if (earlier.isNotEmpty) ...<Widget>[
              if (fresh.isNotEmpty)
                const SizedBox(height: AppLayoutTokens.blockGap),
              AppSectionHead(l10n.notificationsEarlier),
              for (final n in earlier)
                _NotificationRow(
                  notification: n,
                  now: now,
                  inPanes: inPanes,
                  onClear: clear,
                ),
            ],
          ]),
        ),
        PagedFooter<AppNotification>(skeleton: const SizedBox(),
          state: notifications,
          skeleton: const NotificationRowSkeleton(),
          onRetry: () => unawaited(model.retry()),
        ),
      ],
    );
  }
}

/// The name and the rest of the sentence of one row. A sentence that leads
/// with the actor splits there; an event reminder leads with the event's
/// title, which the server sends as a param so the split never reads the
/// sentence's words; a system notice shows the sender over the whole
/// sentence. The server writes the sentence in the account's language.
({String name, String detail}) _split(AppNotification n) {
  var text = n.text.trim();
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  final event = n.params['event'];
  if (n.kind == NotificationKind.eventReminder &&
      event != null &&
      text.startsWith(event)) {
    final rest = text.substring(event.length).trim();
    if (rest.isNotEmpty) return (name: event, detail: rest);
  }
  if (n.actorUsername.isNotEmpty && text.startsWith(n.actorUsername)) {
    final rest = text.substring(n.actorUsername.length).trim();
    if (rest.isNotEmpty) return (name: n.actorUsername, detail: rest);
  }
  return (name: n.actorUsername, detail: text);
}

class _NotificationRow extends ConsumerWidget {
  const _NotificationRow({
    required this.notification,
    required this.now,
    required this.inPanes,
    required this.onClear,
  });

  final AppNotification notification;
  final DateTime now;
  final bool inPanes;
  final void Function(String id) onClear;

  void _open(BuildContext context, WidgetRef ref) {
    // One exhaustive kind to route mapping: payout can never silently ride a
    // grouping getter into OrderDetail (D21).
    final route = notificationRoute(notification);
    if (inPanes && route is PostDetailRoute) {
      ref.read(selectedNotificationPostProvider.notifier).select(route.id);
      return;
    }
    unawaited(route.push<void>(context));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final parts = _split(notification);
    final isEvent = notification.kind == NotificationKind.eventReminder;
    final eventDay = notification.params['when'] == 'tomorrow'
        ? notification.createdAt.add(const Duration(days: 1))
        : notification.createdAt;
    final thumb = notification.thumbUrl;
    final route = notificationRoute(notification);
    final selected =
        inPanes &&
        route is PostDetailRoute &&
        route.id == ref.watch(openNotificationPostProvider);

    final row = NotificationRow(
      name: parts.name,
      detail:
          '${parts.detail} · ${formatAgo(notification.createdAt, now: now)}',
      image: seedMediaImageOrNull(notification.actorAvatarUrl),
      unread: notification.unread,
      thumb: thumb == null ? null : seedMediaImage(thumb),
      date: isEvent
          ? (
              month: formatDayMonth(eventDay).split(' ').last,
              day: '${eventDay.day}',
            )
          : null,
      trailing: switch (notification.kind) {
        NotificationKind.follow => _FollowBackChip(
          username: notification.actorUsername,
        ),
        NotificationKind.liveStarted => const LiveBadge(),
        NotificationKind.parentConsentApproved => Icon(
          AppIcons.shieldCheck,
          color: colors.textSecondary,
        ),
        NotificationKind.parentConsentDeclined => Icon(
          AppIcons.alertCircle,
          color: colors.textSecondary,
        ),
        NotificationKind.parentConsentExpired => Icon(
          AppIcons.clock,
          color: colors.textSecondary,
        ),
        _ => null,
      },
      selected: selected,
      onPressed: () => _open(context, ref),
    );

    return Dismissible(
      key: ValueKey<String>(notification.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onClear(notification.id),
      background: Container(
        color: colors.stateDanger.withValues(alpha: 0.12),
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(
          end: AppLayoutTokens.pageMargin,
        ),
        child: Icon(AppIcons.trash, color: colors.stateDanger),
      ),
      child: row,
    );
  }
}

/// The follow-kind trailing chip: "Follow Back" until the viewer follows,
/// then quiet "Following" whose tap opens the unfollow confirm. One mutation
/// path through FollowGraphController, so every follow surface re-derives
/// with this row; failure rolls back and toasts via runAction.
class _FollowBackChip extends ConsumerWidget {
  const _FollowBackChip({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final follows =
        ref.watch(followGraphControllerProvider)[username] ??
        ref.watch(viewerFollowingSetProvider).value?.contains(username) ??
        false;
    final controller = ref.read(followGraphControllerProvider.notifier);

    Future<void> unfollow() async {
      final confirmed = await showUnfollowConfirmSheet(
        context,
        username: username,
      );
      if (confirmed && context.mounted) {
        await runAction(
          context,
          () => controller.setFollow(username, follow: false),
        );
      }
    }

    return FollowChip(
      key: ValueKey<bool>(follows),
      label: follows ? l10n.exploreFollowing : l10n.notificationsFollowBack,
      following: follows,
      onPressed: follows
          ? () => unawaited(unfollow())
          : () => unawaited(
              runAction(
                context,
                () => controller.setFollow(username, follow: true),
              ),
            ),
    );
  }
}
