import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/profile/presentation/notification_route.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The post open beside the notifications list on an expanded window.
final NotifierProvider<SelectedNotificationPost, String?>
selectedNotificationPostProvider =
    NotifierProvider<SelectedNotificationPost, String?>(
      SelectedNotificationPost.new,
    );

class SelectedNotificationPost extends Notifier<String?> {
  @override
  String? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(String? postId) => state = postId;
}

/// The post open in the pane: the one a row chose, else the first post row of
/// the list, unread ones leading as the list draws them.
final Provider<String?> openNotificationPostProvider = Provider<String?>((ref) {
  final chosen = ref.watch(selectedNotificationPostProvider);
  if (chosen != null) return chosen;
  final notifications = ref.watch(notificationsViewModelProvider).value;
  if (notifications == null) return null;
  for (final unread in <bool>[true, false]) {
    for (final n in notifications) {
      if (n.unread != unread) continue;
      final route = notificationRoute(n);
      if (route is PostDetailRoute) return route.id;
    }
  }
  return null;
});

/// Notifications on an expanded window: the list, and the post a row opened
/// beside it (the first post row is open until another is chosen). The
/// Figma list pane is 409 of the 1006 beside the rail and the post a centred
/// column of 344, with no line between.
class NotificationsSplit extends ConsumerWidget {
  const NotificationsSplit({super.key});

  /// The list pane's share of the room beside the rail (409 of 1006).
  static const double listShare = 409 / 1006;

  /// The post column's width.
  static const double postColumn = 344;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(openNotificationPostProvider);
    final colors = context.appColors;
    return ColoredBox(
      color: colors.bgSurface,
      child: SplitPanes(
        divider: false,
        primaryWidth: (width) => (width * listShare).roundToDouble(),
        primary: const NotificationsScreen(inPanes: true),
        secondary: open == null
            ? const _NoPost()
            : ColoredBox(
                color: colors.bgSurface,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: postColumn),
                    child: PostDetailScreen(
                      key: ValueKey<String>(open),
                      postId: open,
                      embedded: true,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _NoPost extends StatelessWidget {
  const _NoPost();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.bell,
        title: l10n.notificationsSelectTitle,
        body: l10n.notificationsSelectBody,
      ),
    );
  }
}
