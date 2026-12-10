import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notifications_view_model.g.dart';

/// The MI-16 Orders-tab badge — unread order-kind notifications; C10
/// clears it by marking everything read.
@riverpod
Future<int> ordersTabBadge(Ref ref) =>
    ref.watch(notificationRepositoryProvider).unreadOrderCount();

/// The viewer's following set — the C10 follow-row trailing morph
/// (NotificationRow contract: trailing Follow button on follow kinds)
/// reads it; `FollowGraphController` invalidates it after a morph so the
/// rows re-derive with every other follow surface.
@riverpod
Future<Set<String>> viewerFollowingSet(Ref ref) async {
  final me = await ref.watch(profileRepositoryProvider).me();
  if (me == null) return const <String>{};
  final following = await ref
      .watch(postRepositoryProvider)
      .followingOf(me.username);
  return <String>{for (final user in following) user.username};
}

/// Whether a notification of [kind] is listed: a live start only where the
/// deployment runs live (its row would open a viewer that is not there).
bool notificationShown(NotificationKind kind, {required bool live}) =>
    kind != NotificationKind.liveStarted || live;

/// C10's ViewModel — the activity list. Opening the sheet marks all rows
/// read in the REPOSITORY (persisting for the session) without touching
/// the loaded snapshot, so unread tints stay visible for this visit and
/// are gone on the next (the IG read-model).
@riverpod
class NotificationsViewModel extends _$NotificationsViewModel {
  @override
  Future<List<AppNotification>> build() async {
    final live = ref.watch(capabilityShownProvider(Capability.live));
    final repository = ref.watch(notificationRepositoryProvider);
    if (repository is NotificationVisits) {
      (repository as NotificationVisits).beginVisit();
    }
    final all = await repository.notifications();
    ref.read(parentConsentNoticesProvider.notifier).seen(all);
    return <AppNotification>[
      for (final notification in all)
        if (notificationShown(notification.kind, live: live)) notification,
    ];
  }

  Future<void> markAllRead() async {
    await ref.read(notificationRepositoryProvider).markAllRead();
    ref.invalidate(ordersTabBadgeProvider);
  }

  /// C10 swipe-to-clear: the row leaves the list at once (a dismissed row
  /// cannot stay in the tree), then the repository deletes it; the caller
  /// reloads the list when the delete fails.
  Future<void> clear(String id) async {
    if (state.value case final current?) {
      state = AsyncData(<AppNotification>[
        for (final notification in current)
          if (notification.id != id) notification,
      ]);
    }
    await ref.read(notificationRepositoryProvider).remove(id);
    ref.invalidate(ordersTabBadgeProvider);
  }
}
