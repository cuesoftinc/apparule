import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/caught_up_divider.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notification_route.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// C10 — the notifications sheet (pages.md: activity list grouped by
/// day, swipe-to-clear). Unread rows tint + dot for THIS visit; opening
/// the screen marks everything read in the repository, so the state
/// persists to the next visit and clears the MI-16 Orders-tab badge.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _markedRead = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(notificationsViewModelProvider);

    // Mark read once the list has loaded — the loaded snapshot keeps its
    // unread tints; the repository (and tab badge) flip immediately.
    if (!_markedRead && state.hasValue) {
      _markedRead = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          ref.read(notificationsViewModelProvider.notifier).markAllRead(),
        );
      });
    }

    return AppHeaderPage(
      heading: l10n.notificationsTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const HomeRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value) => _NotificationsBody(notifications: value),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(notificationsViewModelProvider),
        ),
        _ => const _NotificationsSkeleton(),
      },
    );
  }
}

/// The C10-loading frame: avatar + line rows.
class _NotificationsSkeleton extends StatelessWidget {
  const _NotificationsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
      ),
      itemCount: 6,
      itemBuilder: (context, index) => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
        child: Row(
          children: <Widget>[
            Skeleton(kind: SkeletonKind.avatar),
            SizedBox(width: AppSpaceTokens.s12),
            Expanded(child: Skeleton()),
          ],
        ),
      ),
    );
  }
}

class _NotificationsBody extends ConsumerWidget {
  const _NotificationsBody({required this.notifications});

  final List<AppNotification> notifications;

  /// Calendar-day grouping: Today · Yesterday · Earlier.
  static String _groupOf(BuildContext context, DateTime at, DateTime now) {
    final l10n = context.l10n;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final delta = today.difference(day).inDays;
    if (delta <= 0) return l10n.notificationsToday;
    if (delta == 1) return l10n.notificationsYesterday;
    return l10n.notificationsEarlier;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (notifications.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.all(AppSpaceTokens.s16),
          ),
          child: EmptyState(
            kind: EmptyStateKind.notifications,
            onCta: () {
              if (context.canPop()) {
                context.pop();
              } else {
                const HomeRoute().go(context);
              }
            },
          ),
        ),
      );
    }

    final now = ref.watch(clockProvider)();
    final rows = <Widget>[];
    String? group;
    for (final notification in notifications) {
      final rowGroup = _groupOf(context, notification.createdAt, now);
      if (rowGroup != group) {
        group = rowGroup;
        rows.add(_GroupHeader(label: rowGroup));
      }
      rows.add(_NotificationRow(notification: notification, now: now));
    }
    rows.add(const CaughtUpDivider());
    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: rows,
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s16,
        AppSpaceTokens.s20,
        AppSpaceTokens.s8,
      ),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: typography.bodyStrong.copyWith(color: colors.textPrimary),
        ),
      ),
    );
  }
}

class _NotificationRow extends ConsumerWidget {
  const _NotificationRow({required this.notification, required this.now});

  final AppNotification notification;
  final DateTime now;

  void _open(BuildContext context) {
    // CLASS 7: one exhaustive kind→route mapping — payout can never
    // silently ride a grouping getter into OrderDetail again (D21).
    unawaited(notificationRoute(notification).push<void>(context));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    // Bold the leading actor username segment (canvas anatomy).
    final text = notification.text;
    final actor = notification.actorUsername;
    final leadsWithActor = text.startsWith(actor);
    final ago = formatAgo(notification.createdAt, now: now);

    final dot = SizedBox(
      width: AppSpaceTokens.s12,
      child: notification.unread
          ? Center(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.accentDefault,
                  borderRadius: BorderRadius.circular(radii.full),
                ),
              ),
            )
          : null,
    );

    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s12,
      ),
      child: Row(
        children: <Widget>[
          dot,
          const SizedBox(width: AppSpaceTokens.s4),
          Avatar(
            name: actor,
            image: seedMediaImageOrNull(notification.actorAvatarUrl),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  if (leadsWithActor) ...<InlineSpan>[
                    TextSpan(
                      text: actor,
                      style: typography.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    TextSpan(text: text.substring(actor.length)),
                  ] else
                    TextSpan(text: text),
                  TextSpan(
                    text: '  $ago',
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              style: typography.body.copyWith(color: colors.textPrimary),
            ),
          ),
          // Trailing per the NotificationRow contract (design.md §8.2b):
          // Follow morph on follow kinds / post thumb / none.
          if (notification.kind == NotificationKind.follow) ...<Widget>[
            const SizedBox(width: AppSpaceTokens.s12),
            _FollowBackButton(username: actor),
          ] else if (notification.thumbUrl case final thumb?) ...<Widget>[
            const SizedBox(width: AppSpaceTokens.s12),
            ClipRRect(
              borderRadius: BorderRadius.circular(radii.md),
              child: Image(
                image: seedMediaImage(thumb),
                width: 44,
                height: 44,
                fit: BoxFit.cover,
              ),
            ),
          ],
        ],
      ),
    );

    return Dismissible(
      key: ValueKey<String>(notification.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => ref
          .read(notificationsViewModelProvider.notifier)
          .clear(notification.id),
      background: Container(
        color: colors.stateDanger.withValues(alpha: 0.12),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpaceTokens.s24),
        child: Icon(LucideIcons.trash2, color: colors.stateDanger),
      ),
      child: AppPressable(
        onPressed: () => _open(context),
        semanticLabel: '${notification.text}. ${l10n.notificationsClearLabel}',
        builder: (context, state) => ColoredBox(
          color: notification.unread ? colors.accentTint : Colors.transparent,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              content,
              ...appControlOverlays(context, state, radius: BorderRadius.zero),
            ],
          ),
        ),
      ),
    );
  }
}

/// The follow-kind trailing morph (MI-7): gradient "Follow" until the
/// viewer follows back, then quiet "Following" whose tap opens the
/// unfollow confirm — one mutation path through FollowGraphController,
/// so C12/C9/C3 re-derive with this row. The optimistic overlay morphs
/// the button THIS frame (`overlay[username] ?? serverValue`, D58),
/// cross-morphing 150ms; failure rolls back and toasts via runAction.
class _FollowBackButton extends ConsumerWidget {
  const _FollowBackButton({required this.username});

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

    return MorphSwap(
      child: Button(
        key: ValueKey<bool>(follows),
        label: follows ? l10n.exploreFollowing : l10n.exploreFollow,
        kind: follows ? ButtonKind.quiet : ButtonKind.gradientPrimary,
        size: ButtonSize.sm,
        onPressed: follows
            ? () => unawaited(unfollow())
            : () => unawaited(
                runAction(
                  context,
                  () => controller.setFollow(username, follow: true),
                ),
              ),
      ),
    );
  }
}
