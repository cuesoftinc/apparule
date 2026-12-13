import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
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
  final notifications = ref.watch(notificationsViewModelProvider).value?.items;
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
/// beside the rail (300 at the least). A pane of [besideMin] or more (a
/// landscape window) holds the post's landscape recipe across its width, the
/// media left and the details and comments right (C84); a narrower pane holds
/// the post centred, sized so the whole post (picture, actions, price,
/// caption and comments) shows on one screen (Figma 958:24964), with no line
/// between.
/// A pane taller than the whole post (portrait) carries the post's comments
/// under it to the pane's foot, as the iPad post page does beside its
/// picture, so the pane never stops half way down the screen.
/// While the list loads both panes show their bones; with nothing in it
/// (Empty, Error) the list's header runs across the region and the state is
/// centred below (C84).
class NotificationsSplit extends ConsumerWidget {
  const NotificationsSplit({super.key});

  /// The list pane's share of the room beside the rail (409 of 1006).
  static const double listShare = 409 / 1006;

  /// The widest the post gets.
  static const double postColumn = 640;

  /// The narrowest the post gets: its likes, comments, repost and send stay
  /// on one line beside the hanger (Figma draws it 345 wide).
  static const double postMin = 340;

  /// The narrowest the list gets when the post needs the room: a row still
  /// shows its name, a line of its sentence and its picture.
  static const double listMin = 260;

  /// The post's sides inside its pane.
  static const double postInset = AppSpaceTokens.s16;

  /// The height the post draws around its 4:5 picture under the window's
  /// top inset: the pane's header, the designer row, the actions, the price
  /// line, two caption lines, the comments link and the time (290 of the
  /// Figma frame's 744, under its 24 status bar).
  static const double postChrome = 290;

  /// The pane width from which the post takes its landscape recipe (media
  /// left, details and comments right) across the whole pane.
  static const double besideMin = 520;

  /// The least room under the post that takes its comments: the Comments
  /// title and two comment rows.
  static const double commentsMin = 200;

  /// The height of the whole post [width] wide, under the window's top
  /// inset: its 4:5 picture and [postChrome].
  static double postHeight(double width) =>
      (width * 5 / 4).ceilToDouble() + postChrome;

  /// The list pane's width in a pair [width] wide: the Figma share, never
  /// under 300, wide enough that the post pane holds no more than the post
  /// at its widest, and narrow enough (down to [listMin]) that the post
  /// keeps [postMin].
  static double listWidth(double width) {
    final list = listPaneWidth(width, share: listShare);
    final rest = width - postColumn - 2 * postInset;
    final want = rest > list ? rest.roundToDouble() : list;
    final most = width - postMin;
    if (want <= most) return want;
    return most < listMin ? listMin : most;
  }

  /// The post's width in a pane [pane] wide and [height] high (under the
  /// window's top inset): as wide as the pane allows, up to [postColumn],
  /// and no wider than lets its picture and [postChrome] fit the height,
  /// but never under [postMin] (nor over the pane).
  static double postWidth(double pane, double height) {
    final room = pane - 2 * postInset;
    final fit = ((height - postChrome) * 4 / 5).floorToDouble();
    var width = room < fit ? room : fit;
    if (width > postColumn) width = postColumn;
    if (width < postMin) width = postMin;
    return width > pane ? pane : width;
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
          child: LayoutBuilder(
            builder: (context, box) {
              final top = MediaQuery.paddingOf(context).top;
              if (open != null && box.maxWidth >= besideMin) {
                final inner = MediaQuery.of(context);
                return MediaQuery(
                  data: inner.copyWith(
                    size: Size(box.maxWidth, inner.size.height),
                  ),
                  child: PostDetailScreen(
                    key: ValueKey<String>(open),
                    postId: open,
                    embedded: true,
                    beside: true,
                  ),
                );
              }
              final width = postWidth(box.maxWidth, box.maxHeight - top);
              final inner = MediaQuery.of(context);
              final post = top + postHeight(width);
              final comments =
                  open != null && box.maxHeight - post >= commentsMin;
              Widget column = MediaQuery(
                data: inner.copyWith(size: Size(width, inner.size.height)),
                child: open == null
                    ? const _PostSkeleton()
                    : PostDetailScreen(
                        key: ValueKey<String>(open),
                        postId: open,
                        embedded: true,
                      ),
              );
              if (comments) {
                column = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SizedBox(height: post, child: column),
                    Expanded(child: _PostComments(postId: open)),
                  ],
                );
              }
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox(width: width, child: column),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The comments under the post in a tall pane: the Comments title and the
/// list to the pane's foot, with no composer (Reply and the comments link
/// open the card, which has one).
class _PostComments extends StatelessWidget {
  const _PostComments({required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          height: 44,
          alignment: Alignment.center,
          child: Text(
            context.l10n.commentsSheetTitle,
            style: context.appType.heading.copyWith(color: colors.textPrimary),
          ),
        ),
        Expanded(
          child: CommentsPanel(
            postId: postId,
            showComposer: false,
          ),
        ),
      ],
    );
  }
}

/// The post pane while the list loads: under the pane header's room, the
/// post's designer row, picture and lines as bones.
class _PostSkeleton extends StatelessWidget {
  const _PostSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      child: Padding(
        padding: EdgeInsets.only(top: 44 + AppSpaceTokens.s8),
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
            AspectRatio(
              aspectRatio: 4 / 5,
              child: AppBone(height: double.infinity),
            ),
            AppBone(width: 220, height: 10),
            AppBone(width: 160, height: 10),
          ],
        ),
      ),
    );
  }
}
