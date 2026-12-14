import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/embedded_paged_list.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// What the Comments Sheet is over: a post or a Reel.
enum CommentsSubjectKind { post, reel }

/// One thing with comments, and the surface drawing them.
@immutable
class CommentsSubject {
  const CommentsSubject(this.kind, this.id);

  final CommentsSubjectKind kind;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is CommentsSubject && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// One row the sheet draws, from either source.
class CommentLine {
  const CommentLine({
    required this.id,
    required this.username,
    required this.name,
    required this.avatar,
    required this.text,
    required this.at,
    required this.likes,
    this.parentId,
    this.isAuthor = false,
    this.pressVerified = false,
    this.buyerVerified = false,
  });

  final String id;

  /// The author's handle, for the profile they open.
  final String username;
  final String name;
  final ImageProvider<Object>? avatar;
  final String text;
  final DateTime at;
  final int likes;
  final String? parentId;
  final bool isAuthor;
  final bool pressVerified;
  final bool buyerVerified;
}

/// The comments of a subject over `PostRepository.commentsPage`: a Reel is a
/// post on the API, so both kinds read `GET /posts/{id}/comments`.
// ignore: specify_nonobvious_property_types, the family type is not exported.
final commentsForProvider = AsyncNotifierProvider.autoDispose
    .family<CommentsForNotifier, PagedState<CommentLine>, CommentsSubject>(
      CommentsForNotifier.new,
    );

class CommentsForNotifier extends PagedNotifier<CommentLine> {
  CommentsForNotifier(this.subject);

  final CommentsSubject subject;
  Future<String?>? _designer;

  @override
  Future<PagedPage<CommentLine>> fetchPage(String? cursor) async {
    final repository = ref.read(postRepositoryProvider);
    final page = await repository.commentsPage(subject.id, cursor: cursor);
    final designer = await (_designer ??= repository
        .post(subject.id)
        .then<String?>((post) => post.designer.username)
        .catchError((Object _) => null));
    return PagedPage<CommentLine>(<CommentLine>[
      for (final c in page.items)
        CommentLine(
          id: c.id,
          username: c.author.username,
          name: c.author.username,
          avatar: seedMediaImageOrNull(
            c.author.avatarUrl,
            width: ImageWidth.avatar,
          ),
          text: c.body,
          at: c.createdAt,
          likes: c.likeCount,
          parentId: c.parentId,
          isAuthor: c.author.username == designer,
          pressVerified: c.author.pressVerified,
          buyerVerified: c.author.buyerVerified,
        ),
    ], page.nextCursor);
  }

  @override
  Object keyOf(CommentLine item) => item.id;
}

/// CommentsBody — the Comments Sheet body (Figma 539:51744): Loading as
/// skeleton rows, Empty, Error with Retry, or the list of
/// [CommentRow]s on the Feed or Reels surface, a page at a time as the
/// sheet scrolls. Counts and ages format through `formatCount` and
/// `formatAgo` against [now].
class CommentsBody extends ConsumerWidget {
  const CommentsBody({
    required this.subject,
    required this.surface,
    required this.now,
    super.key,
  });

  final CommentsSubject subject;
  final CommentSurface surface;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comments = ref.watch(commentsForProvider(subject));
    final notifier = commentsForProvider(subject).notifier;
    return comments.when(
      loading: () => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < 5; i++) const CommentRowSkeleton(),
        ],
      ),
      error: (_, _) => SizedBox(
        height: 240,
        child: Center(
          child: StateMessage.loadFailed(
            context,
            message: context.l10n.copy073,
            onRetry: () => ref.invalidate(commentsForProvider(subject)),
          ),
        ),
      ),
      data: (pages) => pages.items.isEmpty
          ? const SizedBox(
              height: 280,
              child: EmptyStateBody(kind: EmptyStateKind.comments),
            )
          : EmbeddedPagedList<CommentLine>(
              state: pages,
              onLoadMore: () => unawaited(ref.read(notifier).loadMore()),
              onRetry: () => unawaited(ref.read(notifier).retry()),
              skeleton: const CommentRowSkeleton(),
              itemBuilder: (context, row) => CommentRow(
                name: row.name,
                image: row.avatar,
                onAuthor: () {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  unawaited(
                    router.push<void>(
                      PublicProfileRoute(username: row.username).location,
                    ),
                  );
                },
                onLongPress: () => unawaited(
                  reportComment(context, id: row.id, author: row.username),
                ),
                text: row.text,
                pressVerified: row.pressVerified,
                buyerVerified: row.buyerVerified,
                onPressVerified: () {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  unawaited(
                    router.push<void>(
                      PressProfileRoute(username: row.username).location,
                    ),
                  );
                },
                age: formatAgo(row.at, now: now),
                surface: surface,
                kind: row.isAuthor
                    ? CommentKind.author
                    : row.parentId == null
                    ? CommentKind.comment
                    : CommentKind.reply,
                indent: row.parentId != null,
                likeCount: row.likes == 0 ? null : formatCount(row.likes),
              ),
            ),
    );
  }
}

/// Opens the Comments Sheet over [subject] (Figma 539:51744): from the
/// feed, Reels and Post Detail. [surface] picks the Feed or Reels drawing.
Future<void> showCommentsSheet(
  BuildContext context, {
  required CommentsSubject subject,
  required CommentSurface surface,
  required DateTime now,
}) => Sheet.show<void>(
  context,
  title: context.l10n.commentsSheetTitle,
  child: CommentsBody(subject: subject, surface: surface, now: now),
);
