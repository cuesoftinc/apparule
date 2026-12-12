import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_post.dart' show FeedPostPart;
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/whole_picture.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/profile/presentation/viewer_composer_avatar.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/review_sheets.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
    this.beside = false,
    super.key,
  });

  final String postId;

  /// Embedded in a pane wide enough for the post's landscape recipe: the
  /// media on the left and the details and comments beside it (C84), never
  /// the phone post at phone width with empty bands either side.
  final bool beside;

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
    // On a medium or expanded window they sit centred in the whole page
    // under the full-width header (C84).
    final wide = !embedded && !context.windowClass.isCompact;
    Widget card(Widget child) => wide
        ? AdaptiveStateArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpaceTokens.s16),
              child: child,
            ),
          )
        : Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                top: ios ? 162 : 220,
                start: AppSpaceTokens.s16,
                end: AppSpaceTokens.s16,
              ),
              child: child,
            ),
          );

    if (wide && state.hasValue) {
      return _PostPanes(post: state.requireValue);
    }

    if (wide && state.isLoading && !state.hasValue && !state.hasError) {
      return const _PostPanes();
    }

    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        // Deep-linked (`/p/{post_id}` app link) with an empty stack.
        const HomeRoute().go(context);
      }
    }

    final title = l10n.postDetailTitle;
    final backLabel = embedded ? null : l10n.screenBackLabel;
    final onBack = embedded ? null : back;
    return switch (state) {
      AsyncValue(:final value?) when beside => _PostBeside(post: value),
      AsyncValue(:final value?) => _PostDetailBody(
        post: value,
        title: title,
        backLabel: backLabel,
        onBack: onBack,
      ),
      AsyncError() => AppScreen(
        title: title,
        backLabel: backLabel,
        onBack: onBack,
        background: colors.bgSurface,
        body: _failed(context, ref, state, card),
      ),
      _ => _PostDetailFrame(
        postId: postId,
        title: title,
        backLabel: backLabel,
        onBack: onBack,
        list: (inset) => SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: inset,
          child: const SkeletonRow(kind: SkeletonRowKind.feedPost),
        ),
      ),
    };
  }

  Widget _failed(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<Post> state,
    Widget Function(Widget child) card,
  ) {
    final l10n = context.l10n;
    return switch (state) {
      AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
        card(
          EmptyState(
            kind: EmptyStateKind.postUnavailable,
            onCta: () => const HomeRoute().go(context),
          ),
        ),
      _ => card(
        StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: l10n.postErrorTitle,
          body: l10n.homeErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: () => ref.invalidate(postDetailViewModelProvider(postId)),
        ),
      ),
    };
  }
}

class _PostDetailBody extends ConsumerWidget {
  const _PostDetailBody({
    required this.post,
    required this.title,
    required this.backLabel,
    required this.onBack,
  });

  final Post post;
  final String title;
  final String? backLabel;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    return _PostDetailFrame(
      postId: post.id,
      title: title,
      backLabel: backLabel,
      onBack: onBack,
      list: (inset) => ListView(
        padding: inset,
        children: <Widget>[
          PostFeedCard(
            opensDetail: false,
            post: post,
            ring: storyRingOf(post.designer.username, tray),
            onRequest: () => whenMeasured(
              context,
              ref,
              () =>
                  unawaited(RequestRoute(postId: post.id).push<void>(context)),
            ),
            onAuthorBlocked: () => leaveScreen(context),
            onDeleted: () => leaveScreen(context),
          ),
          // The post's main action is on the page, not only in its menu.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s16,
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
            ),
            child: Button(
              label: context.l10n.postRequestCta,
              expand: true,
              onPressed: () => whenMeasured(
                context,
                ref,
                () => unawaited(
                  RequestRoute(postId: post.id).push<void>(context),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: ReviewsEntry(
              scope: LookReviews(post.id),
              designerName: post.designer.username,
            ),
          ),
        ],
      ),
    );
  }
}

/// The list under the floating composer; the composer posts a comment through
/// the engagement façade, which refreshes the count on every surface.
class _PostDetailFrame extends ConsumerStatefulWidget {
  const _PostDetailFrame({
    required this.postId,
    required this.list,
    required this.title,
    required this.backLabel,
    required this.onBack,
  });

  final String postId;
  final String title;
  final String? backLabel;
  final VoidCallback? onBack;

  /// The list, given the bottom inset that clears the floating composer.
  final Widget Function(EdgeInsetsGeometry inset) list;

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
    // The header hides as the post scrolls and the floating composer rides
    // the foot; the iPad frames draw no composer under the post: the
    // comments card has one.
    return AppScreen(
      title: widget.title,
      backLabel: widget.backLabel,
      onBack: widget.onBack,
      background: context.appColors.bgSurface,
      bottomBar: context.windowClass.isCompact
          ? AppComposer(
              controller: _composer,
              hint: l10n.postAddComment,
              sendLabel: l10n.commentsSendLabel,
              outside: const <Widget>[ViewerComposerAvatar()],
              sendText: l10n.composerPost,
              onSend: (_) => unawaited(_send()),
            )
          : null,
      body: Builder(
        builder: (context) =>
            widget.list(appScrollPadding(context, EdgeInsets.zero)),
      ),
    );
  }
}

/// The post in a wide pane (Notifications beside its list on a landscape
/// window): the media at 4:5 down the left, and beside it the details and
/// the comments, filling the pane's width with no empty bands (C84).
class _PostBeside extends ConsumerWidget {
  const _PostBeside({required this.post});

  final Post post;

  /// The media's share of the pane beside the details.
  static const double _mediaShare =
      AdaptiveMetrics.postMedia /
      (AdaptiveMetrics.postMedia + AdaptiveMetrics.postDetails);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    final ring = storyRingOf(post.designer.username, tray);
    final l10n = context.l10n;
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, box) {
        const inset = AppSpaceTokens.s16;
        final content = box.maxWidth - 2 * inset - AppSpaceTokens.s16;
        final width = (content * _mediaShare)
            .clamp(0.0, (box.maxHeight - inset) / 1.25)
            .floorToDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: inset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: width,
                height: width * 1.25,
                child: PostFeedCard(
                  post: post,
                  ring: ring,
                  part: FeedPostPart.media,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s16),
              Expanded(
                child: Column(
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: box.maxHeight * 0.55,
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
                        style: context.appType.heading.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: CommentsPanel(
                        postId: post.id,
                        showComposer: false,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Post Detail on a medium or expanded window (C84), across the page beside
/// the rail. Landscape: the media at 4:5 down the left, and beside it the
/// header, the details and the comments. Portrait: [_PostPortrait], the
/// media across the page with the details and the comments under it in one
/// scroll. With no [post] it is the loading page
/// (Figma Post Detail and Comments · Loading, 1047:156795): the media block,
/// the caption lines and loading comment rows in the same places.
class _PostPanes extends ConsumerWidget {
  const _PostPanes({this.post});

  final Post? post;

  /// The media's share of the page's width beside the details.
  static const double _mediaShare =
      AdaptiveMetrics.postMedia /
      (AdaptiveMetrics.postMedia + AdaptiveMetrics.postDetails);

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final post = this.post;
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    final ring = post == null
        ? StoryRingKind.seen
        : storyRingOf(post.designer.username, tray);
    final page = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final margin = FeedPageLayout.margin(context);
    final landscape = AdaptiveMetrics.isLandscape(context.windowSize);
    final content = page.width - 2 * margin;

    final header = AppHeader(
      title: l10n.postDetailTitle,
      backLabel: l10n.screenBackLabel,
      onBack: () => _back(context),
    );

    Widget media(double width) => SizedBox(
      width: width,
      height: width * 1.25,
      child: post == null
          ? Skeleton.block(
              width: width,
              height: width * 1.25,
              radius: context.appRadii.lg,
            )
          : PostFeedCard(
              opensDetail: false,
              post: post,
              ring: ring,
              part: FeedPostPart.media,
            ),
    );

    final details = post == null
        ? const ExcludeSemantics(child: _DetailsLoading())
        : SingleChildScrollView(
            child: PostFeedCard(
              opensDetail: false,
              post: post,
              ring: ring,
              part: FeedPostPart.details,
              onRequest: () => whenMeasured(
                context,
                ref,
                () => unawaited(
                  RequestRoute(postId: post.id).push<void>(context),
                ),
              ),
              onAuthorBlocked: () => leaveScreen(context),
              onDeleted: () => leaveScreen(context),
            ),
          );

    final commentsTitle = Container(
      height: 44,
      alignment: Alignment.center,
      child: Text(
        l10n.commentsSheetTitle,
        style: type.heading.copyWith(color: colors.textPrimary),
      ),
    );

    final comments = post == null
        ? const Expanded(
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
          )
        : Expanded(
            child: CommentsPanel(
              postId: post.id,
              showComposer: false,
            ),
          );

    if (landscape) {
      final room = page.height - safe.vertical - 2 * AppSpaceTokens.s16;
      final width = (content * _mediaShare)
          .clamp(0.0, room / 1.25)
          .floorToDouble();
      return Scaffold(
        backgroundColor: colors.bgSurface,
        body: SafeArea(
          top: false,
          bottom: false,
          // The details keep their phone 16 px sides inside the margin.
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: margin,
              end: FeedPageLayout.phoneInset(context),
            ),
            child: Row(
              children: <Widget>[
                Center(child: media(width)),
                const SizedBox(width: AppSpaceTokens.s24),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      SafeArea(bottom: false, child: header),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: page.height * 0.45,
                        ),
                        child: details,
                      ),
                      commentsTitle,
                      comments,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _PostPortrait(
      post: post,
      header: header,
      media: post == null
          ? const Skeleton.block(
              width: double.infinity,
              height: double.infinity,
              radius: 0,
            )
          // The picture on the page's own ground: no blurred mat running
          // under the rail.
          : ColoredBox(
              color: colors.bgSurface,
              child: LayoutBuilder(
                builder: (context, box) => Center(
                  child: SizedBox.fromSize(
                    size: WholePicture.fit(box.biggest, 0.8),
                    child: PostFeedCard(
                      opensDetail: false,
                      post: post,
                      ring: ring,
                      part: FeedPostPart.media,
                    ),
                  ),
                ),
              ),
            ),
      details: post == null
          ? const ExcludeSemantics(child: _DetailsLoading())
          : PostFeedCard(
              opensDetail: false,
              post: post,
              ring: ring,
              part: FeedPostPart.details,
              onRequest: () => whenMeasured(
                context,
                ref,
                () => unawaited(
                  RequestRoute(postId: post.id).push<void>(context),
                ),
              ),
              onAuthorBlocked: () => leaveScreen(context),
              onDeleted: () => leaveScreen(context),
            ),
      commentsTitle: commentsTitle,
    );
  }
}

/// Post Detail in a portrait iPad window (C84): one page that scrolls under
/// the header. The post's media spans the page, whole at its 4:5 shape over
/// a soft fill of itself where the window's height caps it, then the
/// details and the comments across the page. As in the iPad frames, the
/// composer is in the comments card (the comments link and Reply open it).
class _PostPortrait extends StatelessWidget {
  const _PostPortrait({
    required this.post,
    required this.header,
    required this.media,
    required this.details,
    required this.commentsTitle,
  });

  final Post? post;
  final Widget header;
  final Widget media;
  final Widget details;
  final Widget commentsTitle;

  /// The most of the window's height the media takes, so the details start
  /// on the first screen.
  static const double mediaCap = 0.62;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final post = this.post;
    final page = MediaQuery.sizeOf(context);
    final margin = FeedPageLayout.margin(context);
    final content = page.width - 2 * margin;
    final mediaHeight = <double>[
      content * 1.25,
      page.height * mediaCap,
    ].reduce((a, b) => a < b ? a : b).floorToDouble();
    final inset = FeedPageLayout.phoneInset(context);
    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SafeArea(bottom: false, child: header),
          Expanded(
            child: CustomScrollView(
              physics: post == null
                  ? const NeverScrollableScrollPhysics()
                  : null,
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: SizedBox(height: mediaHeight, child: media),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverToBoxAdapter(child: details),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s8,
                    margin,
                    0,
                  ),
                  sliver: const SliverToBoxAdapter(child: AppDivider()),
                ),
                SliverToBoxAdapter(child: commentsTitle),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    0,
                    inset,
                    AppSpaceTokens.s24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: post == null
                        ? const ExcludeSemantics(
                            child: Column(
                              children: <Widget>[
                                SkeletonRow(kind: SkeletonRowKind.notification),
                                SkeletonRow(kind: SkeletonRowKind.notification),
                                SkeletonRow(kind: SkeletonRowKind.notification),
                              ],
                            ),
                          )
                        : CommentsPanel(
                            postId: post.id,
                            showComposer: false,
                            inScroll: true,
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

/// The details' loading lines: the author, the price and two caption lines.
class _DetailsLoading extends StatelessWidget {
  const _DetailsLoading();

  @override
  Widget build(BuildContext context) => const Padding(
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
  );
}
