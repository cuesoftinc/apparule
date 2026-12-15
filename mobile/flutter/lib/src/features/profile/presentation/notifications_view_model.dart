import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncNotifierProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notifications_view_model.g.dart';

/// Every unread notification, read once for the Home bell's dot and the
/// Orders tab badge (N250: each read its own at launch). Marking read,
/// clearing a row or blocking someone invalidates this one read.
@riverpod
Future<List<AppNotification>> unreadNotifications(Ref ref) =>
    ref.watch(notificationRepositoryProvider).unread();

/// The MI-16 Orders-tab badge — unread order-kind notifications; C10
/// clears it by marking everything read.
@riverpod
Future<int> ordersTabBadge(Ref ref) async => (await ref.watch(
  unreadNotificationsProvider.future,
)).where((note) => note.kind.isOrderKind).length;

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

/// C10's ViewModel — the activity list, a page at a time. Opening the sheet
/// marks all rows read in the REPOSITORY (persisting for the session)
/// without touching the loaded snapshot, so unread tints stay visible for
/// this visit and are gone on the next (the IG read-model).
final AsyncNotifierProvider<NotificationsViewModel, PagedState<AppNotification>>
notificationsViewModelProvider =
    AsyncNotifierProvider.autoDispose<
      NotificationsViewModel,
      PagedState<AppNotification>
    >(NotificationsViewModel.new);

class NotificationsViewModel extends PagedNotifier<AppNotification> {
  /// Rows cleared by swipe whose delete may still be in flight: a refresh
  /// does not bring them back.
  final Set<String> _cleared = <String>{};

  @override
  Future<PagedState<AppNotification>> build() {
    ref.watch(capabilityShownProvider(Capability.live));
    final repository = ref.watch(notificationRepositoryProvider);
    if (repository is NotificationVisits) {
      (repository as NotificationVisits).beginVisit();
    }
    _cleared.clear();
    return super.build();
  }

  @override
  Future<PagedPage<AppNotification>> fetchPage(String? cursor) async {
    final live = ref.read(capabilityShownProvider(Capability.live));
    final page = await ref
        .read(notificationRepositoryProvider)
        .notificationsPage(cursor: cursor);
    ref.read(parentConsentNoticesProvider.notifier).seen(page.items);
    return PagedPage<AppNotification>(<AppNotification>[
      for (final notification in page.items)
        if (notificationShown(notification.kind, live: live)) notification,
    ], page.nextCursor);
  }

  @override
  Object keyOf(AppNotification item) => item.id;

  @override
  List<AppNotification> reconcile(
    List<AppNotification> fresh,
    List<AppNotification> current,
  ) => <AppNotification>[
    for (final notification in fresh)
      if (!_cleared.contains(notification.id)) notification,
  ];

  Future<void> markAllRead() async {
    await ref.read(notificationRepositoryProvider).markAllRead();
    ref.invalidate(unreadNotificationsProvider);
  }

  /// C10 swipe-to-clear: the row leaves the list at once (a dismissed row
  /// cannot stay in the tree), then the repository deletes it; the caller
  /// reloads the list when the delete fails.
  Future<void> clear(String id) async {
    _cleared.add(id);
    mutate(
      (items) => <AppNotification>[
        for (final notification in items)
          if (notification.id != id) notification,
      ],
    );
    try {
      await ref.read(notificationRepositoryProvider).remove(id);
    } on Object {
      _cleared.remove(id);
      rethrow;
    }
    ref.invalidate(unreadNotificationsProvider);
  }
}
