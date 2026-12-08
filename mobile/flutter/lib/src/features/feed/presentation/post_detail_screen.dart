import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/comment_composer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_post.dart' show FeedPostPart;
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Post Detail: the Figma `Post Detail` frames. An inline "Post" header, the
/// same `Feed Post` card Home draws (media, actions, price, caption, the
/// comments link and age) and the comment composer pinned beneath, in
/// Default, Loading, Error and No Access. Request This Outfit lives in the
/// post's ⋯ sheet, since the frames draw no button for it.
class PostDetailScreen extends ConsumerWidget {
  const PostDetailScreen({
    required this.postId,
    this.embedded = false,
    super.key,
  });

  final String postId;

  /// Drawn inside a pane (Notifications on an expanded window): the single
  /// column, never the media-beside-details layout, and a title with no back
  /// arrow.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(postDetailViewModelProvider(postId));
    final ios = AppPlatform.resolve(context).isIos;
    final colors = context.appColors;

    // Figma: the Error and No Access cards start 162 dp (iOS) or 220 dp
    // (Android) below the header.
    Widget card(Widget child) => Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: ios ? 162 : 220, left: 16, right: 16),
        child: child,
      ),
    );

    if (!embedded && context.windowClass.isExpanded && state.hasValue) {
      return _PostPanes(post: state.requireValue);
    }

    if (!embedded &&
        context.windowClass.isExpanded &&
        state.isLoading &&
        !state.hasValue &&
        !state.hasError) {
      return const _PostPanesLoading();
    }

    return Scaffold(
      backgroundColor: colors.bgSurface,
      // Figma: an inline Header on the white screen, with no bar fill.
      body: Column(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: AppHeader(
              title: l10n.postDetailTitle,
              backLabel: embedded ? null : l10n.screenBackLabel,
              onBack: embedded
                  ? null
                  : () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        // Deep-linked (`/p/{post_id}` app link) with an empty
                        // stack.
                        const HomeRoute().go(context);
                      }
                    },
            ),
          ),
          Expanded(child: _body(context, ref, state, card)),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<Post> state,
    Widget Function(Widget child) card,
  ) {
    final l10n = context.l10n;
    return switch (state) {
      AsyncValue(:final value?) => _PostDetailBody(post: value),
      AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
        card(
          EmptyState(
            kind: EmptyStateKind.postUnavailable,
            onCta: () => const HomeRoute().go(context),
          ),
        ),
      AsyncError() => card(
        StateMessage(
          kind: StateMessageKind.error,
          icon: LucideIcons.circleAlert,
          title: l10n.postErrorTitle,
          body: l10n.homeErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: () => ref.invalidate(postDetailViewModelProvider(postId)),
        ),
      ),
      _ => _PostDetailFrame(
        postId: postId,
        list: const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: SkeletonRow(kind: SkeletonRowKind.feedPost),
        ),
      ),
    };
  }
}

class _PostDetailBody extends ConsumerWidget {
  const _PostDetailBody({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    return _PostDetailFrame(
      postId: post.id,
      list: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          PostFeedCard(
            post: post,
            ring: storyRingOf(post.designer.username, tray),
            onRequest: () =>
                unawaited(RequestRoute(postId: post.id).push<void>(context)),
            onAuthorBlocked: () => leaveScreen(context),
          ),
        ],
      ),
    );
  }
}

/// The list over the pinned composer; the composer posts a comment through
/// the engagement façade, which refreshes the count on every surface.
class _PostDetailFrame extends ConsumerStatefulWidget {
  const _PostDetailFrame({required this.postId, required this.list});

  final String postId;
  final Widget list;

  @override
  ConsumerState<_PostDetailFrame> createState() => _PostDetailFrameState();
}

class _PostDetailFrameState extends ConsumerState<_PostDetailFrame> {
  final TextEditingController _composer = TextEditingController();

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _composer.text.trim();
    if (body.isEmpty) return;
    final ok = await runAction(
      context,
      () => ref
          .read(engagementActionsProvider.notifier)
          .addComment(widget.postId, body),
    );
    if (!ok || !mounted) return;
    _composer.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: <Widget>[
        // Figma: Android leaves 8 dp between the header and the post.
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              top: AppPlatform.resolve(context).isIos ? 0 : 8,
            ),
            child: widget.list,
          ),
        ),
        // The iPad frames draw no composer under the post: the comments card
        // has one.
        if (context.windowClass.isCompact)
          ColoredBox(
            color: context.appColors.bgSurface,
            child: SafeArea(
              top: false,
              child: CommentComposer(
                controller: _composer,
                hint: l10n.postAddComment,
                sendLabel: l10n.commentsSendLabel,
                onSend: () => unawaited(_send()),
              ),
            ),
          ),
      ],
    );
  }
}

/// Post Detail on an expanded window: the media at 4:5 on the left, and on
/// the right the header, the details and the comments with their composer.
class _PostPanes extends ConsumerWidget {
  const _PostPanes({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    final ring = storyRingOf(post.designer.username, tray);
    final width = MediaQuery.sizeOf(context).width;
    final media =
        (width *
                AdaptiveMetrics.postMedia /
                (AdaptiveMetrics.postMedia + AdaptiveMetrics.postDetails))
            .roundToDouble();
    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: Row(
        children: <Widget>[
          SizedBox(
            width: media,
            child: Center(
              child: SizedBox(
                width: media,
                height: media * 1.25,
                child: PostFeedCard(
                  post: post,
                  ring: ring,
                  part: FeedPostPart.media,
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: <Widget>[
                SafeArea(
                  bottom: false,
                  child: AppHeader(
                    title: l10n.postDetailTitle,
                    backLabel: l10n.screenBackLabel,
                    onBack: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        const HomeRoute().go(context);
                      }
                    },
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                  ),
                  child: SingleChildScrollView(
                    child: PostFeedCard(
                      post: post,
                      ring: ring,
                      part: FeedPostPart.details,
                      onRequest: () => unawaited(
                        RequestRoute(postId: post.id).push<void>(context),
                      ),
                      onAuthorBlocked: () => leaveScreen(context),
                    ),
                  ),
                ),
                Container(
                  height: 44,
                  alignment: Alignment.center,
                  child: Text(
                    l10n.commentsSheetTitle,
                    style: type.heading.copyWith(color: colors.textPrimary),
                  ),
                ),
                Expanded(
                  child: CommentsPanel(
                    postId: post.id,
                    showComposer: false,
                    bottomInset: MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Post Detail loading on an expanded window (Figma Post Detail and Comments
/// · Loading, 1047:156795): the 4:5 media block on the left, and on the right
/// the header, the caption lines, the Comments title and loading comment
/// rows.
class _PostPanesLoading extends StatelessWidget {
  const _PostPanesLoading();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final width = MediaQuery.sizeOf(context).width;
    final media =
        (width *
                AdaptiveMetrics.postMedia /
                (AdaptiveMetrics.postMedia + AdaptiveMetrics.postDetails))
            .roundToDouble();
    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: Row(
        children: <Widget>[
          SizedBox(
            width: media,
            child: Center(
              child: Skeleton.block(
                width: media,
                height: media * 1.25,
                radius: 0,
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: <Widget>[
                SafeArea(
                  bottom: false,
                  child: AppHeader(
                    title: l10n.postDetailTitle,
                    backLabel: l10n.screenBackLabel,
                    onBack: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        const HomeRoute().go(context);
                      }
                    },
                  ),
                ),
                const ExcludeSemantics(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpaceTokens.s16,
                      AppSpaceTokens.s12,
                      AppSpaceTokens.s16,
                      AppSpaceTokens.s12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        Row(
                          spacing: AppSpaceTokens.s12,
                          children: <Widget>[
                            Skeleton.block(width: 36, height: 36, round: true),
                            Skeleton.block(width: 120, height: 12),
                          ],
                        ),
                        Skeleton.block(width: 96, height: 12),
                        Skeleton.block(width: 240, height: 12),
                        Skeleton.block(width: 180, height: 12),
                      ],
                    ),
                  ),
                ),
                Container(
                  height: 44,
                  alignment: Alignment.center,
                  child: Text(
                    l10n.commentsSheetTitle,
                    style: type.heading.copyWith(color: colors.textPrimary),
                  ),
                ),
                const Expanded(
                  child: ExcludeSemantics(
                    child: SingleChildScrollView(
                      physics: NeverScrollableScrollPhysics(),
                      child: Column(
                        children: <Widget>[
                          SkeletonRow(kind: SkeletonRowKind.notification),
                          SkeletonRow(kind: SkeletonRowKind.notification),
                          SkeletonRow(kind: SkeletonRowKind.notification),
                          SkeletonRow(kind: SkeletonRowKind.notification),
                          SkeletonRow(kind: SkeletonRowKind.notification),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
