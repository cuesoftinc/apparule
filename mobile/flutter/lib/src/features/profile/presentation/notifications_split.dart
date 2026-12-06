import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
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

/// Notifications on an expanded window: the list, and the post a row opened
/// beside it. A post is drawn as one centred column of 346.
class NotificationsSplit extends ConsumerWidget {
  const NotificationsSplit({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(selectedNotificationPostProvider);
    final colors = context.appColors;
    return SplitPanes(
      primaryWidth: (width) => 400,
      primary: const NotificationsScreen(inPanes: true),
      secondary: open == null
          ? const _NoPost()
          : ColoredBox(
              color: colors.bgSurface,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 346),
                  child: PostDetailScreen(
                    key: ValueKey<String>(open),
                    postId: open,
                    embedded: true,
                    onBack: () => ref
                        .read(selectedNotificationPostProvider.notifier)
                        .select(null),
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
