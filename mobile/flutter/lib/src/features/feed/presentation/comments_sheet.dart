import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/error_state.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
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

/// The comments of a subject over `PostRepository.comments`: a Reel is a
/// post on the API, so both kinds read `GET /posts/{id}/comments`.
// ignore: specify_nonobvious_property_types
final commentsForProvider = FutureProvider.autoDispose
    .family<List<CommentLine>, CommentsSubject>((ref, subject) async {
      final repository = ref.watch(postRepositoryProvider);
      final rows = await repository.comments(subject.id);
      final designer = await repository
          .post(subject.id)
          .then<String?>((post) => post.designer.username)
          .catchError((Object _) => null);
      return <CommentLine>[
        for (final c in rows)
          CommentLine(
            id: c.id,
            username: c.author.username,
            name: c.author.username,
            avatar: seedMediaImageOrNull(c.author.avatarUrl),
            text: c.body,
            at: c.createdAt,
            likes: c.likeCount,
            parentId: c.parentId,
            isAuthor: c.author.username == designer,
            pressVerified: c.author.pressVerified,
            buyerVerified: c.author.buyerVerified,
          ),
      ];
    });

/// CommentsBody — the Comments Sheet body (Figma 539:51744): Loading as
/// skeleton rows, Empty, Error with Retry, or the list of
/// [CommentRow]s on the Feed or Reels surface. Counts and ages format
/// through `formatCount` and `formatAgo` against [now].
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
    return comments.when(
      loading: () => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < 5; i++)
            const SkeletonRow(kind: SkeletonRowKind.notification),
        ],
      ),
      error: (_, _) => SizedBox(
        height: 240,
        child: ErrorState(
          message: context.l10n.copy073,
          onRetry: () => ref.invalidate(commentsForProvider(subject)),
        ),
      ),
      data: (rows) => rows.isEmpty
          ? const SizedBox(
              height: 280,
              child: EmptyStateBody(kind: EmptyStateKind.comments),
            )
          : ListView(
              shrinkWrap: true,
              children: <Widget>[
                for (final row in rows)
                  CommentRow(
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
              ],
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
