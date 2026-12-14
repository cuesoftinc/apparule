import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/embedded_paged_list.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/docked_footer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/sheet.dart' show Sheet, sheetCardWidth;
import 'package:apparule/src/core/ui/sheet_route.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/comment_delete_confirm.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/viewer_composer_avatar.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNTabBarRouteObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the comments of a post: the full-height route on a phone, and from
/// medium windows up a card on the window-wide modal host, centred on the
/// whole window.
Future<void> showPostComments(BuildContext context, String postId) {
  if (context.windowClass.isCompact) {
    return PostCommentsRoute(id: postId).push<void>(context);
  }
  return Sheet.showCard<void>(
    context,
    (context) => CommentsScreen(postId: postId),
  );
}

/// The Figma `Comments Sheet State` (Context Feed): a 20 dp top radius
/// sheet over the dimmed screen with a handle, the title, the comment list
/// (or Loading, Empty, Error), the quick reactions and the composer.
/// Rendered as a transparent route (routes.dart), so what opened it stays
/// visible beneath the dim; the handle zone drags to dismiss.
class CommentsScreen extends ConsumerStatefulWidget {
  const CommentsScreen({required this.postId, super.key});

  final String postId;

  @override
  ConsumerState<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends ConsumerState<CommentsScreen> {
  /// Handle drag offset: the sheet follows the finger down.
  double _dragOffset = 0;

  /// The composer's text when the sheet opened, so closing asks before it
  /// drops a typed comment.
  final SheetDrafts _drafts = SheetDrafts();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _drafts.snapshot(context);
    });
    // A transparent route the observer cannot see: the native tab bar steps
    // aside while this sheet covers it.
    CNTabBarRouteObserver.markAnyModalActive();
  }

  @override
  void dispose() {
    _drafts.dispose();
    CNTabBarRouteObserver.markAnyModalInactive();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragOffset = (_dragOffset + details.delta.dy).clamp(0, double.infinity);
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final close = _dragOffset > 120 || velocity > 700;
    setState(() => _dragOffset = 0);
    if (close) unawaited(_dismiss());
  }

  /// Closes the sheet (a tap outside, a drag down or Back), asking first
  /// when the composer holds a comment that would be lost.
  Future<void> _dismiss() async {
    if (_drafts.changed(context)) {
      final sure = await SheetDrafts.confirmDiscard(context);
      if (sure != true || !mounted) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context).isIos;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Figma sheet: 581 dp of content over the system inset (the frame's 24 dp
    // safe area), never taller than the screen below the status bar.
    // From medium windows up it is a centred card, 553 high with every
    // corner 20 and no handle (the iPad frames), 540 wide at the mini and 580
    // at the 11 inch.
    final card = context.windowClass.hasRail;
    final inset = keyboard > 0 || card ? 0.0 : media.padding.bottom;
    final height = card
        ? math.min<double>(553, media.size.height - keyboard - 2 * 32)
        : math.min(
            640 + inset,
            media.size.height -
                keyboard -
                media.padding.top -
                AppSpaceTokens.s12,
          );
    // The card centres on the whole window, as the cards of the modal host
    // do, also when this route sits in the region beside the rail.
    final window = WindowInfo.maybeOf(context)?.size ?? media.size;
    final shift = (window.width - media.size.width).clamp(0.0, window.width);
    final cardWidth = sheetCardWidth(window);
    final cardLeft = card ? (window.width - cardWidth) / 2 - shift : 0.0;
    final cardRight = card ? media.size.width - cardLeft - cardWidth : 0.0;
    final cardBottom = card
        ? keyboard + math.max(32.0, (media.size.height - keyboard - height) / 2)
        : keyboard;

    // Back on this route asks too; every close goes through [_dismiss].
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_dismiss());
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _drafts.snapshot(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: <Widget>[
              Positioned(
                top: media.padding.top,
                left: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(_dismiss()),
                ),
              ),
              PositionedDirectional(
                start: cardLeft,
                end: cardRight,
                bottom: cardBottom,
                height: height,
                child: Transform.translate(
                  offset: Offset(0, _dragOffset),
                  child: ClipRRect(
                    borderRadius: card
                        ? BorderRadius.circular(context.appRadii.xl)
                        : BorderRadius.vertical(
                            top: Radius.circular(context.appRadii.xl),
                          ),
                    child: ColoredBox(
                      color: colors.bgSurface,
                      child: Column(
                        children: <Widget>[
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: _handleDragUpdate,
                            onVerticalDragEnd: _handleDragEnd,
                            child: Column(
                              children: <Widget>[
                                SizedBox(
                                  height: card
                                      ? 1
                                      : ios
                                      ? 32
                                      : 48,
                                  child: card
                                      ? null
                                      : Align(
                                          alignment: Alignment.topCenter,
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              top: ios
                                                  ? AppSpaceTokens.s12
                                                  : AppSpaceTokens.s24,
                                            ),
                                            child: Container(
                                              width: ios ? 36 : 32,
                                              height: ios ? 5 : 4,
                                              decoration: BoxDecoration(
                                                color: colors.lineStrong,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      context.appRadii.full,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                                Container(
                                  height: AppLayoutTokens.topBarHeight,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppLayoutTokens.pageMargin,
                                  ),
                                  child: Text(
                                    l10n.commentsSheetTitle,
                                    style: type.heading.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: MediaQuery(
                              // The sheet already rides above the keyboard and
                              // ends at the system inset, so the floating
                              // composer answers to neither again.
                              data: media.copyWith(
                                viewInsets: media.viewInsets.copyWith(
                                  bottom: 0,
                                ),
                                viewPadding: media.viewPadding.copyWith(
                                  bottom: inset > 0
                                      ? media.viewPadding.bottom
                                      : 0,
                                ),
                                padding: media.padding.copyWith(bottom: 0),
                              ),
                              child: CommentsPanel(postId: widget.postId),
                            ),
                          ),
                        ],
                      ),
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
}

/// The comment list with the reply strip, the quick reactions and the
/// composer: the body of the comments sheet and the comments pane beside a
/// post on an expanded window.
class CommentsPanel extends ConsumerStatefulWidget {
  const CommentsPanel({
    required this.postId,
    this.showComposer = true,
    this.inScroll = false,
    super.key,
  });

  final String postId;

  /// Laid out at its own height inside a page that scrolls (a post on an
  /// iPad in portrait): the rows do not scroll on their own.
  final bool inScroll;

  /// False beside a post on the iPad (the Figma pane has no composer): Reply
  /// and the comments link open the card, which has one.
  final bool showComposer;

  @override
  ConsumerState<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends ConsumerState<CommentsPanel> {
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  /// Armed reply target: the composer posts under this parent.
  PostComment? _replyTo;

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_composer.text.trim().isEmpty) return;
    final body = _composer.text;
    // Replies to replies thread under the top-level parent.
    final parentId = _replyTo?.parentId ?? _replyTo?.id;
    // The row shows and the composer clears at once; the text returns if
    // the send fails.
    final sending = runAction(
      context,
      () => ref
          .read(commentsViewModelProvider(widget.postId).notifier)
          .addComment(body, parentId: parentId),
    );
    _composer.clear();
    setState(() => _replyTo = null);
    // Show the row that was just posted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
    });
    final ok = await sending;
    if (!ok && mounted && _composer.text.isEmpty) _composer.text = body;
  }

  /// Opens a commenter's profile; the card on the modal host closes first so
  /// the profile is not left under it.
  void _openProfile(String username) {
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context);
    if (navigator == ModalHost.navigatorKey.currentState) navigator.pop();
    unawaited(
      router.push<void>(PublicProfileRoute(username: username).location),
    );
  }

  void _armReply(PostComment comment) {
    setState(() => _replyTo = comment);
    _composer.text = '@${comment.author.username} ';
    _composer.selection = TextSelection.collapsed(
      offset: _composer.text.length,
    );
    _composerFocus.requestFocus();
  }

  void _react(String emoji) {
    final text = _composer.text + emoji;
    _composer.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Long-press: Delete for the comment's author or the post's author, else
  /// the Report sheet (a report on one's own comment is refused).
  Future<void> _comment(
    BuildContext context,
    PostComment comment,
    String? postAuthor,
  ) async {
    final container = ProviderScope.containerOf(context);
    final mayDelete =
        !isPendingComment(comment) &&
        (await viewerOwns(container, comment.author.username) ||
            (postAuthor != null && await viewerOwns(container, postAuthor)));
    if (!context.mounted) return;
    if (!mayDelete) {
      await reportComment(
        context,
        id: comment.id,
        author: comment.author.username,
      );
      return;
    }
    if (!await showCommentDeleteConfirm(context) || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.commentDeleteFailed;
    try {
      await ref
          .read(commentsViewModelProvider(widget.postId).notifier)
          .deleteComment(comment.id);
    } on Object {
      showAppToastOn(messenger, failed, kind: ToastKind.error);
    }
  }

  CommentRow _row(
    BuildContext context,
    PostComment comment,
    DateTime now,
    String? authorUsername,
  ) {
    final l10n = context.l10n;
    return CommentRow(
      key: ValueKey<String>(comment.id),
      name: comment.author.username,
      image: seedMediaImageOrNull(
        comment.author.avatarUrl,
        width: ImageWidth.avatar,
      ),
      text: comment.body,
      age: formatAgo(comment.createdAt, now: now),
      kind: comment.author.username == authorUsername
          ? CommentKind.author
          : comment.parentId != null
          ? CommentKind.reply
          : CommentKind.comment,
      indent: comment.parentId != null,
      authorLabel: l10n.commentsAuthorTag,
      replyText: l10n.commentsReply,
      replyLabel: l10n.commentsReplyLabel(comment.author.username),
      profileLabel: l10n.feedViewProfile(comment.author.username),
      pressVerified: comment.author.pressVerified,
      buyerVerified: comment.author.buyerVerified,
      onPressVerified: () => unawaited(
        PressProfileRoute(
          username: comment.author.username,
        ).push<void>(context),
      ),
      liked: comment.liked,
      likeCount: comment.likeCount > 0 ? formatCount(comment.likeCount) : null,
      onAuthor: () => _openProfile(comment.author.username),
      onLongPress: () => unawaited(_comment(context, comment, authorUsername)),
      onReply: () => widget.showComposer
          ? _armReply(comment)
          : unawaited(showPostComments(context, widget.postId)),
      onLike: () => unawaited(
        runAction(
          context,
          () => ref
              .read(commentsViewModelProvider(widget.postId).notifier)
              .toggleCommentLike(comment.id),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    AsyncValue<PagedState<PostComment>> state,
    PagedState<PostComment>? pages,
    String? authorUsername,
  ) {
    final l10n = context.l10n;
    final now = ref.watch(clockProvider)();
    final notifier = commentsViewModelProvider(widget.postId).notifier;
    return switch (state) {
      AsyncValue(hasValue: true) when pages!.items.isEmpty => Center(
        child: StateMessage(
          kind: StateMessageKind.empty,
          icon: AppIcons.comment,
          title: l10n.commentsEmptyTitle,
          body: l10n.commentsEmptyBody,
        ),
      ),
      AsyncValue(hasValue: true) when widget.inScroll =>
        EmbeddedPagedList<PostComment>(
          state: pages!,
          onLoadMore: () => unawaited(ref.read(notifier).loadMore()),
          onRetry: () => unawaited(ref.read(notifier).retry()),
          skeleton: const CommentRowSkeleton(),
          itemBuilder: (context, comment) =>
              _row(context, comment, now, authorUsername),
        ),
      AsyncValue(hasValue: true) => PagedListView<PostComment>(
        state: pages!,
        controller: _scroll,
        screenInsets: widget.showComposer,
        onRefresh: () => runAction(context, ref.read(notifier).refresh),
        onLoadMore: () => unawaited(ref.read(notifier).loadMore()),
        onRetry: () => unawaited(ref.read(notifier).retry()),
        skeleton: const CommentRowSkeleton(),
        itemBuilder: (context, comment, index) =>
            _row(context, comment, now, authorUsername),
      ),
      AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
        Center(
          child: EmptyState(
            kind: EmptyStateKind.postUnavailable,
            onCta: () => const HomeRoute().go(context),
          ),
        ),
      AsyncError() => Center(
        child: StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: l10n.commentsErrorTitle,
          body: l10n.homeErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: () =>
              ref.invalidate(commentsViewModelProvider(widget.postId)),
        ),
      ),
      _ => const _CommentsSkeleton(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = commentPagesWithoutBlocked(
      ref.watch(commentsViewModelProvider(widget.postId)),
      ref.watch(blockedAuthorsProvider),
    );
    final loaded = state.value;
    final pages = loaded?.copyWith(items: threadComments(loaded.items));
    final comments = pages?.items ?? const <PostComment>[];
    final authorUsername = ref
        .watch(postDetailViewModelProvider(widget.postId))
        .value
        ?.designer
        .username;
    final content = Builder(
      builder: (context) => _content(context, state, pages, authorUsername),
    );
    if (!widget.showComposer) {
      return Column(
        mainAxisSize: widget.inScroll ? MainAxisSize.min : MainAxisSize.max,
        children: <Widget>[
          if (widget.inScroll)
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: comments.isEmpty ? AppSpaceTokens.s32 : 0,
              ),
              child: content,
            )
          else
            Expanded(child: content),
          // The page has no composer of its own: this row opens the one in
          // the comments sheet.
          _AddCommentRow(postId: widget.postId),
        ],
      );
    }
    return DockedFooterHost(
      body: content,
      ground: context.appColors.bgSurface,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayoutTokens.itemGap,
        children: <Widget>[
          if (_replyTo case final replyTo?)
            AppComposerReplyChip(
              label: l10n.commentsReplyingTo(replyTo.author.username),
              cancelLabel: l10n.commentsCancelReply,
              onCancel: () => setState(() => _replyTo = null),
            ),
          // The reactions sit above the composer only with a list of
          // comments (not in Loading, Empty or Error).
          if (state.hasValue && comments.isNotEmpty)
            AppComposerReactions(
              reactions: const <String>[
                '❤️',
                '😂',
                '😮',
                '😍',
                '👏',
                '🔥',
                '😢',
                '🙌',
              ],
              onReact: _react,
            ),
          AppComposer(
            controller: _composer,
            focusNode: _composerFocus,
            hint: l10n.postAddComment,
            sendLabel: l10n.commentsSendLabel,
            outside: const <Widget>[ViewerComposerAvatar()],
            sendText: l10n.composerPost,
            onSend: (_) => unawaited(_send()),
          ),
        ],
      ),
    );
  }
}

/// The Figma `Comment Skeleton` rows: five [CommentRowSkeleton]s from the top
/// of the list, as the loaded rows sit.
class _CommentsSkeleton extends StatelessWidget {
  const _CommentsSkeleton();

  @override
  Widget build(BuildContext context) {
    // Clipped, never overflowing, where the panel is shorter than five rows.
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < 5; i++) const CommentRowSkeleton(),
        ],
      ),
    );
  }
}

/// The row under a comment list with no composer: the viewer's avatar and
/// Add a comment, opening the comments sheet.
class _AddCommentRow extends StatelessWidget {
  const _AddCommentRow({required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppTapArea(
      onPressed: () => unawaited(showPostComments(context, postId)),
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: l10n.postAddComment,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
          vertical: AppSpaceTokens.s12,
        ),
        child: Row(
          spacing: AppLayoutTokens.itemGap,
          children: <Widget>[
            const ViewerComposerAvatar(),
            Expanded(
              child: Text(
                l10n.postAddComment,
                style: context.appType.body.copyWith(
                  color: context.appColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
