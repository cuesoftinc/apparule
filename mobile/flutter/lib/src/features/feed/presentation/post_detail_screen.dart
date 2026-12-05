import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/comment_composer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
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
  const PostDetailScreen({required this.postId, super.key});

  final String postId;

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

    return Scaffold(
      backgroundColor: colors.bgSurface,
      // Figma: an inline Header on the white screen, with no bar fill.
      body: Column(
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
                  // Deep-linked (`/p/{post_id}` app link) with an empty stack.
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
      AsyncError(:final error) when isNotFound(error) => card(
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
