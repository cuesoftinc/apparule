import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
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

/// Notifications on an iPad window with room for two panes (portrait too):
/// the list, and the post a row opened beside it (the first post row is
/// open until another is chosen). The Figma list pane is 409 of the 1006
/// beside the rail (300 at the least) and the post fills the pane beside it
/// (up to [postColumn]), with no line between. While the list loads both
/// panes show their bones; with nothing in it (Empty, Error) the list's
/// header runs across the region and the state is centred below (C84).
class NotificationsSplit extends ConsumerWidget {
  const NotificationsSplit({super.key});

  /// The list pane's share of the room beside the rail (409 of 1006).
  static const double listShare = 409 / 1006;

  /// The widest the post gets in its pane; the pane is never wider than
  /// the post and its two 16 sides, so the post reaches the window's edge
  /// (C84).
  static const double postColumn = 640;

  /// The post's sides inside its pane.
  static const double postInset = AppSpaceTokens.s16;

  /// The list pane's width in a pair [width] wide: the Figma share, never
  /// under 300, and wide enough that the post pane holds no more than the
  /// post at its widest.
  static double listWidth(double width) {
    final list = listPaneWidth(width, share: listShare);
    final rest = width - postColumn - 2 * postInset;
    return rest > list ? rest.roundToDouble() : list;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(notificationsViewModelProvider);
    final open = ref.watch(openNotificationPostProvider);
    final colors = context.appColors;
    final loading = !state.hasValue && !state.hasError;
    if (open == null && !loading) {
      return ColoredBox(
        color: colors.bgSurface,
        child: const NotificationsScreen(alone: true),
      );
    }
    return ColoredBox(
      color: colors.bgSurface,
      child: SplitPanes(
        divider: false,
        primaryWidth: listWidth,
        primary: const NotificationsScreen(inPanes: true),
        secondary: ColoredBox(
          color: colors.bgSurface,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: postInset),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: postColumn),
              child: open == null
                  ? const _PostSkeleton()
                  : PostDetailScreen(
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

/// The post pane while the list loads: the post's header, picture and
/// lines as bones.
class _PostSkeleton extends StatelessWidget {
  const _PostSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpaceTokens.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                AppBone(width: 36, height: 36, circle: true),
                AppBone(width: 140, height: 10),
              ],
            ),
            SizedBox(width: double.infinity, child: AppBone(height: 400)),
            AppBone(width: 220, height: 10),
            AppBone(width: 160, height: 10),
          ],
        ),
      ),
    );
  }
}
