import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/docked_footer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/profile/presentation/viewer_composer_avatar.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The eight reactions of the Figma Reels Comments Sheet.
const List<String> _reactions = <String>[
  '❤️',
  '😂',
  '😮',
  '😍',
  '👏',
  '🔥',
  '😢',
  '🙌',
];

/// Who posted a Reel, by its id, for the Author tag on their comments; null
/// when the Reel cannot be read.
// ignore: specify_nonobvious_property_types
final reelDesignerProvider = FutureProvider.autoDispose.family<String?, String>(
  (ref, id) => ref
      .watch(reelRepositoryProvider)
      .reel(id)
      .then<String?>((reel) => reel.designer)
      .catchError((Object _) => null),
);

/// Opens the Figma `Comments Sheet` (Context Reels, 539:51744) over the Reel
/// [reelId]: a 605 dp dark sheet with the handle, the title, the comment
/// list, the eight quick reactions and the composer. Both platforms centre
/// the title; Android has the taller handle row. [onCommented] runs after
/// each comment the viewer posts.
Future<void> showReelCommentsSheet(
  BuildContext context, {
  required String reelId,
  required DateTime now,
  VoidCallback? onCommented,
}) {
  // From medium windows up the sheet is a centred card on the window-wide
  // host, its scrim dimming the rail too.
  if (!context.windowClass.isCompact) {
    return Sheet.showCard<void>(
      context,
      (_) => Theme(
        data: AppTheme.dark(),
        child: ReelCommentsSheet(
          reelId: reelId,
          now: now,
          onCommented: onCommented,
        ),
      ),
    );
  }
  return Sheet.showBuilt<void>(
    context,
    (_) => Theme(
      data: AppTheme.dark(),
      child: ReelCommentsSheet(
        reelId: reelId,
        now: now,
        onCommented: onCommented,
      ),
    ),
  );
}

/// The sheet body; see [showReelCommentsSheet].
class ReelCommentsSheet extends ConsumerStatefulWidget {
  const ReelCommentsSheet({
    required this.reelId,
    required this.now,
    this.platform,
    this.panel = false,
    this.onClose,
    this.keyboardLift = 0,
    this.onCommented,
    super.key,
  });

  final String reelId;
  final DateTime now;

  /// Runs after each comment the viewer posts (the Reel's count moved).
  final VoidCallback? onCommented;

  /// Drawn beside the player on an expanded window, not as a sheet.
  final bool panel;

  /// Drawn docked in the player's column on a medium window, with a Close in
  /// its head, not as a sheet; null otherwise.
  final VoidCallback? onClose;

  /// How far the software keyboard covers the panel or docked card's foot:
  /// the composer rides up by it.
  final double keyboardLift;
  final AppPlatform? platform;

  @override
  ConsumerState<ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _ReelCommentsSheetState extends ConsumerState<ReelCommentsSheet> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  double _drag = 0;

  /// Armed reply target: the composer posts under this parent.
  PostComment? _replyTo;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _dragUpdate(DragUpdateDetails details) =>
      setState(() => _drag = math.max(0, _drag + details.delta.dy));

  void _dragEnd(DragEndDetails details) {
    if (_drag > 120 || (details.primaryVelocity ?? 0) > 700) {
      Navigator.of(context).pop();
    } else {
      setState(() => _drag = 0);
    }
  }

  /// Posts the composer through `POST /posts/{id}/comments`: the row shows
  /// and the composer clears at once, and the text returns if the send fails.
  Future<void> _send() async {
    if (_text.text.trim().isEmpty) return;
    final body = _text.text;
    // Replies to replies thread under the top-level parent.
    final parentId = _replyTo?.parentId ?? _replyTo?.id;
    final sending = runAction(
      context,
      () => ref
          .read(commentsViewModelProvider(widget.reelId).notifier)
          .addComment(body, parentId: parentId),
    );
    _text.clear();
    setState(() => _replyTo = null);
    widget.onCommented?.call();
    final ok = await sending;
    if (!ok && mounted && _text.text.isEmpty) _text.text = body;
  }

  void _armReply(PostComment comment) {
    setState(() => _replyTo = comment);
    _text.text = '@${comment.author.username} ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _focus.requestFocus();
  }

  /// Opens a commenter's profile; the sheet closes first, the panel stays.
  void _openProfile(String username) {
    final router = GoRouter.of(context);
    if (!widget.panel) Navigator.of(context).pop();
    unawaited(
      router.push<void>(PublicProfileRoute(username: username).location),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final l10n = context.l10n;
    final ios = AppPlatform.resolve(context, widget.platform).isIos;
    final media = MediaQuery.of(context);
    final state = commentPagesWithoutBlocked(
      ref.watch(commentsViewModelProvider(widget.reelId)),
      ref.watch(blockedAuthorsProvider),
    );
    final loaded = state.value;
    final pages = loaded?.copyWith(items: threadComments(loaded.items));
    final comments = pages?.items ?? const <PostComment>[];
    final author = ref.watch(reelDesignerProvider(widget.reelId)).value;
    final height = media.size.height * 0.85 < 605
        ? media.size.height * 0.85
        : 605.0;
    // From medium windows up the sheet is a centred card with every corner
    // round and no handle, its title on a 38 high head; on an expanded
    // window the panel beside the player.
    final docked = widget.onClose != null;
    final card = !widget.panel && !docked && context.windowClass.hasRail;
    final headless = widget.panel || docked || card;
    final radius = widget.panel
        ? BorderRadius.circular(32)
        : docked || card
        ? BorderRadius.circular(context.appRadii.xl)
        : BorderRadius.vertical(top: Radius.circular(context.appRadii.xl));
    Widget framed(Widget child) {
      if (widget.panel || docked) {
        return Padding(
          padding: EdgeInsets.only(bottom: widget.keyboardLift),
          child: child,
        );
      }
      if (card) {
        return Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: Center(
            child: Transform.translate(
              offset: Offset(0, _drag),
              child: SizedBox(
                height: math.min(600, media.size.height * 0.85),
                width: sheetCardWidth(media.size),
                child: child,
              ),
            ),
          ),
        );
      }
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(height: height, child: child),
      );
    }

    final title = Text(
      l10n.reelsCommentsTitle,
      textAlign: TextAlign.center,
      style: type.heading.copyWith(color: colors.textPrimary),
    );
    return framed(
      ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: colors.bgImmersive,
          child: Column(
            children: <Widget>[
              if (headless)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: card ? _dragUpdate : null,
                  onVerticalDragEnd: card ? _dragEnd : null,
                  child: SizedBox(
                    width: double.infinity,
                    height: AppLayoutTokens.topBarHeight,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        title,
                        if (docked)
                          Positioned.directional(
                            textDirection: Directionality.of(context),
                            end: AppSpaceTokens.s4,
                            child: AppIconButton(
                              icon: AppIcons.close,
                              size: AppIconButtonSize.s,
                              style: AppIconButtonStyle.bare,
                              semanticLabel: l10n.storyCloseLabel,
                              onPressed: widget.onClose,
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else ...<Widget>[
                SizedBox(
                  height: ios ? 28 : 48,
                  child: Center(
                    child: Container(
                      width: ios ? 36 : 32,
                      height: ios ? 5 : 4,
                      decoration: BoxDecoration(
                        color: colors.lineStrong,
                        borderRadius: BorderRadius.circular(
                          context.appRadii.full,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppLayoutTokens.pageMargin,
                    vertical: AppSpaceTokens.s8,
                  ),
                  child: SizedBox(width: double.infinity, child: title),
                ),
              ],
              Expanded(
                child: MediaQuery(
                  // A card and the beside-the-player panel already ride above
                  // the keyboard and stop short of the system inset.
                  data: card || docked || widget.panel
                      ? media.copyWith(
                          viewInsets: media.viewInsets.copyWith(bottom: 0),
                          viewPadding: media.viewPadding.copyWith(bottom: 0),
                        )
                      : media,
                  child: DockedFooterHost(
                    body: Builder(
                      builder: (context) => switch (state) {
                        AsyncValue(hasValue: true) when comments.isEmpty =>
                          Center(
                            child: StateMessage(
                              kind: StateMessageKind.empty,
                              icon: EmptyStateKind.comments.icon,
                              title: EmptyStateKind.comments.title(
                                context.l10n,
                              ),
                              body: EmptyStateKind.comments.body(context.l10n),
                            ),
                          ),
                        AsyncValue(hasValue: true) => _list(
                          context,
                          pages!,
                          author,
                        ),
                        AsyncError() => Center(
                          child: StateMessage(
                            kind: StateMessageKind.error,
                            icon: AppIcons.alertCircle,
                            title: l10n.reelsCommentsError,
                            body: l10n.reelsErrorBody,
                            actionLabel: l10n.homeTryAgain,
                            onAction: () => ref.invalidate(
                              commentsViewModelProvider(widget.reelId),
                            ),
                          ),
                        ),
                        _ => const _CommentsLoading(),
                      },
                    ),
                    ground: colors.bgImmersive,
                    footer: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        if (_replyTo case final replyTo?)
                          AppComposerReplyChip(
                            variant: AppComposerVariant.onImmersive,
                            label: l10n.commentsReplyingTo(
                              replyTo.author.username,
                            ),
                            cancelLabel: l10n.commentsCancelReply,
                            onCancel: () => setState(() => _replyTo = null),
                          ),
                        if (state.hasValue && comments.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpaceTokens.s8,
                            ),
                            child: QuickReactions(
                              reactions: _reactions,
                              emojiSize: AppIconTokens.sm,
                              onReact: (emoji) {
                                _text.text = '${_text.text}$emoji';
                                _text.selection = TextSelection.collapsed(
                                  offset: _text.text.length,
                                );
                              },
                            ),
                          ),
                        AppComposer(
                          variant: AppComposerVariant.onImmersive,
                          controller: _text,
                          focusNode: _focus,
                          hint: l10n.reelsCommentsPlaceholder,
                          sendLabel: l10n.reelsCommentsSend,
                          outside: const <Widget>[ViewerComposerAvatar()],
                          sendText: l10n.composerPost,
                          onSend: (_) => unawaited(_send()),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    PagedState<PostComment> pages,
    String? author,
  ) {
    final l10n = context.l10n;
    final notifier = commentsViewModelProvider(widget.reelId).notifier;
    return PagedListView<PostComment>(
      state: pages,
      onRefresh: () => runAction(context, ref.read(notifier).refresh),
      onLoadMore: () => unawaited(ref.read(notifier).loadMore()),
      onRetry: () => unawaited(ref.read(notifier).retry()),
      itemBuilder: (context, comment, i) {
        final username = comment.author.username;
        return CommentRow(
          key: ValueKey<String>(comment.id),
          name: username,
          image: seedMediaImageOrNull(comment.author.avatarUrl),
          text: comment.body,
          age: formatAgo(comment.createdAt, now: widget.now),
          surface: CommentSurface.reels,
          kind: username == author
              ? CommentKind.author
              : comment.parentId == null
              ? CommentKind.comment
              : CommentKind.reply,
          indent: comment.parentId != null,
          authorLabel: l10n.commentsAuthorTag,
          replyText: l10n.commentsReply,
          replyLabel: l10n.commentsReplyLabel(username),
          profileLabel: l10n.feedViewProfile(username),
          pressVerified: comment.author.pressVerified,
          buyerVerified: comment.author.buyerVerified,
          onPressVerified: () => unawaited(
            PressProfileRoute(username: username).push<void>(context),
          ),
          liked: comment.liked,
          likeCount: comment.likeCount > 0
              ? formatCount(comment.likeCount)
              : null,
          onAuthor: () => _openProfile(username),
          onLongPress: () => unawaited(
            reportComment(context, id: comment.id, author: username),
          ),
          onReply: () => _armReply(comment),
          onLike: () => unawaited(
            runAction(
              context,
              () => ref.read(notifier).toggleCommentLike(comment.id),
            ),
          ),
        );
      },
    );
  }
}

/// The comments panel beside the iPad player while the Reels load: the
/// panel's ground and title over the placeholder rows.
class ReelCommentsPanelLoading extends StatelessWidget {
  const ReelCommentsPanelLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: ColoredBox(
        color: colors.bgImmersive,
        child: Column(
          children: <Widget>[
            SizedBox(
              height: AppLayoutTokens.topBarHeight,
              child: Center(
                child: Text(
                  context.l10n.reelsCommentsTitle,
                  style: type.heading.copyWith(color: colors.textPrimary),
                ),
              ),
            ),
            const Expanded(child: _CommentsLoading()),
          ],
        ),
      ),
    );
  }
}

/// Loading: three placeholder rows, a ring and two lines each.
class _CommentsLoading extends StatelessWidget {
  const _CommentsLoading();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[_LoadingRow(), _LoadingRow(), _LoadingRow()],
      ),
    );
  }
}

class _LoadingRow extends StatelessWidget {
  const _LoadingRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: AppLayoutTokens.pageMargin),
      child: Row(
        children: <Widget>[
          Skeleton.block(width: 44, height: 44, round: true),
          SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: double.infinity, height: 12),
                Skeleton.block(width: 140, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
