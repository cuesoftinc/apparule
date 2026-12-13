import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/whole_picture.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Figma `Under Review` screen (449:9892): an own item held back for a
/// person to check, with the banner, the item, the step track and what
/// happens next; Loading (697:87050), Error (697:87115) and No Access
/// (697:87180) are its other pages. No Access is what the engine answers for
/// an item that is not the viewer's.
class UnderReviewScreen extends ConsumerStatefulWidget {
  const UnderReviewScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<UnderReviewScreen> createState() => _UnderReviewScreenState();
}

enum _Page { loading, ready, failed, noAccess }

class _UnderReviewScreenState extends ConsumerState<UnderReviewScreen> {
  _Page _page = _Page.loading;
  late ReviewItem _item;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _page = _Page.loading);
    try {
      final item = await ref
          .read(safetyRepositoryProvider)
          .reviewItem(widget.id);
      if (!mounted) return;
      setState(() {
        _item = item;
        _page = _Page.ready;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _page = isNoAccess(error) || isNotFound(error)
            ? _Page.noAccess
            : _Page.failed,
      );
    }
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      const ProfileRoute().go(context);
    }
  }

  List<Widget> _actions(BuildContext context) {
    final l10n = context.l10n;
    return <Widget>[
      Button(
        label: l10n.safetyReviewProfile,
        expand: true,
        onPressed: _page == _Page.ready ? _leave : null,
      ),
      Button(
        label: l10n.safetyReviewGuidelines,
        kind: ButtonKind.ghost,
        expand: true,
        onPressed: () => unawaited(
          launchUrl(Uri.parse(kTermsUrl), mode: LaunchMode.externalApplication),
        ),
      ),
    ];
  }

  Widget _state(BuildContext context) {
    final l10n = context.l10n;
    return _page == _Page.failed
        ? StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.safetyReviewErrorTitle,
            body: l10n.safetyReviewErrorBody,
            actionLabel: l10n.safetyReviewRetry,
            onAction: () => unawaited(_load()),
          )
        : StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.lock,
            title: l10n.safetyReviewNoAccessTitle,
            body: l10n.safetyReviewNoAccessBody,
            actionLabel: l10n.safetyReviewProfile,
            onAction: _leave,
          );
  }

  /// Under Review on a medium or expanded window (C84): the item's picture
  /// across the top in portrait and down the left in landscape, with the
  /// banner, the item, the step track and what happens next beside or under
  /// it; Error and No Access sit centred under the full-width header.
  Widget _wide(BuildContext context) {
    final l10n = context.l10n;
    final header = AppHeader(
      title: l10n.safetyReviewTitle,
      onBack: _leave,
      backLabel: l10n.safetyReviewBack,
    );
    if (_page == _Page.failed || _page == _Page.noAccess) {
      return Scaffold(
        backgroundColor: context.pageGround,
        body: SafeArea(
          bottom: false,
          child: AdaptiveStateArea(
            header: header,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppLayoutTokens.pageMargin),
              child: _state(context),
            ),
          ),
        ),
      );
    }
    final ready = _page == _Page.ready;
    final image = ready ? seedMediaImageOrNull(_item.imageUrl) : null;
    // The item is shown whole (its head and hem), never cut to the box.
    final picture = image == null
        ? const SizedBox.expand()
        : WholePicture(image: image);
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: _actions(context),
    );
    final window = context.windowSize;
    if (AdaptiveMetrics.isLandscape(window)) {
      final copy = ready
          ? _Ready(item: _item, wide: true)
          : const _ReadySkeleton(wide: true);
      return AdaptiveMediaPage(
        topRow: header,
        ground: context.pageGround,
        mediaBuilder: (context, _) => picture,
        copyBuilder: (context, _) => copy,
        actions: actions,
      );
    }
    // Portrait: the header across the top, the picture across the page
    // under it, then the copy with the actions beside it, both from the top.
    final page = MediaQuery.sizeOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final content = page.width - 2 * margin;
    // Two columns at every portrait width, so the copy reaches both page
    // margins; loading draws the same two columns.
    final columnWidth = (content - AdaptiveMetrics.columnGap) / 2;
    final bottom = MediaQuery.paddingOf(
      context,
    ).bottom.clamp(AdaptiveMediaPage.bottomRoom, double.infinity);
    return Scaffold(
      backgroundColor: context.pageGround,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: margin - AppLayoutTokens.pageMargin,
              ),
              child: header,
            ),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: (page.height * _portraitMediaShare).roundToDouble(),
                    child: ColoredBox(
                      color: context.appColors.bgRaised,
                      child: picture,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    margin - AppLayoutTokens.pageMargin,
                    AppSpaceTokens.s24,
                    margin - AppLayoutTokens.pageMargin,
                    bottom,
                  ),
                  sliver: SliverToBoxAdapter(
                    // The item's status in one column; what happens next and
                    // the actions in the other.
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: columnWidth + 2 * AppLayoutTokens.pageMargin,
                          child: ready
                              ? _Ready(
                                  item: _item,
                                  wide: true,
                                  part: _ReadyPart.status,
                                )
                              : const _ReadySkeleton(
                                  wide: true,
                                  part: _ReadyPart.status,
                                ),
                        ),
                        const SizedBox(
                          width:
                              AdaptiveMetrics.columnGap -
                              AppSpaceTokens.s2 * AppLayoutTokens.pageMargin,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              if (ready)
                                _Ready(
                                  item: _item,
                                  wide: true,
                                  part: _ReadyPart.next,
                                )
                              else
                                const _ReadySkeleton(
                                  wide: true,
                                  part: _ReadyPart.next,
                                ),
                              const SizedBox(height: AppSpaceTokens.s24),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppLayoutTokens.pageMargin,
                                ),
                                child: actions,
                              ),
                            ],
                          ),
                        ),
                      ],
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

  /// The share of a portrait window the picture takes; the copy and the
  /// actions beside it take the rest.
  static const double _portraitMediaShare = 0.6;

  @override
  Widget build(BuildContext context) {
    if (!context.windowClass.isCompact) return _wide(context);
    final l10n = context.l10n;
    final withActions = _page == _Page.ready || _page == _Page.loading;
    return AppScreen(
      title: l10n.safetyReviewTitle,
      onBack: _leave,
      backLabel: l10n.safetyReviewBack,
      actions: <Widget>[if (withActions) ..._actions(context)],
      actionPlacement: AppActionPlacement.endOfContent,
      body: Builder(
        builder: (context) => switch (_page) {
          _Page.loading => ListView(
            physics: const NeverScrollableScrollPhysics(),
            padding: appScrollPadding(
              context,
              const EdgeInsets.only(top: AppSpaceTokens.s8),
            ),
            children: const <Widget>[_ReadySkeleton(), AppScreenTail()],
          ),
          _Page.ready => ListView(
            padding: appScrollPadding(
              context,
              const EdgeInsets.only(top: AppSpaceTokens.s8),
            ),
            children: <Widget>[
              _Ready(item: _item),
              const AppScreenTail(),
            ],
          ),
          _Page.failed || _Page.noAccess => Center(child: _state(context)),
        },
      ),
    );
  }
}

/// The loading drawing of [_Ready], part for part: the banner row, the item's
/// row (no thumbnail beside the picture), the step track, and the three "what
/// happens next" lines, in the same paddings.
class _ReadySkeleton extends StatelessWidget {
  const _ReadySkeleton({this.wide = false, this.part = _ReadyPart.all});

  final bool wide;
  final _ReadyPart part;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final status = part != _ReadyPart.next;
    final upNext = part != _ReadyPart.status;
    Widget next(int lines) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        const Skeleton.block(
          width: AppIconTokens.sm,
          height: AppIconTokens.sm,
          radius: 6,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (var i = 0; i < lines; i++)
                SkeletonTextLine(
                  style: type.body,
                  width: i == lines - 1 && lines > 1 ? 200 : null,
                ),
            ],
          ),
        ),
      ],
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (status) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: context.appColors.lineHairline),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppLayoutTokens.pageMargin,
                    vertical: AppLayoutTokens.itemGap,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s12,
                    children: <Widget>[
                      const Skeleton.block(
                        width: AppIconTokens.md,
                        height: AppIconTokens.md,
                        round: true,
                      ),
                      Expanded(
                        child: Column(
                          spacing: AppSpaceTokens.s2,
                          children: <Widget>[
                            SkeletonTextLine(
                              style: type.bodyStrong,
                              width: 180,
                            ),
                            Column(
                              children: <Widget>[
                                SkeletonTextLine(style: type.caption),
                                SkeletonTextLine(
                                  style: type.caption,
                                  width: 200,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppLayoutTokens.pageMargin,
                AppLayoutTokens.itemGap,
                AppLayoutTokens.pageMargin,
                0,
              ),
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  if (!wide)
                    Skeleton.block(
                      width: 56,
                      height: 56,
                      radius: context.appRadii.md,
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s2,
                      children: <Widget>[
                        SkeletonTextLine(style: type.bodyStrong, width: 200),
                        SkeletonTextLine(style: type.caption, width: 100),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppLayoutTokens.pageMargin,
                AppLayoutTokens.blockGap,
                AppLayoutTokens.pageMargin,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Row(
                    spacing: AppSpaceTokens.s6,
                    children: <Widget>[
                      for (var i = 0; i < 2; i++)
                        const Expanded(
                          child: Skeleton.block(
                            width: double.infinity,
                            height: 3,
                            radius: 2,
                          ),
                        ),
                    ],
                  ),
                  SkeletonTextLine(style: type.body, width: 120),
                ],
              ),
            ),
          ],
          if (upNext)
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppLayoutTokens.pageMargin,
                status ? AppLayoutTokens.sectionGap : AppSpaceTokens.s8,
                AppLayoutTokens.pageMargin,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s16,
                children: <Widget>[
                  SkeletonTextLine(style: type.bodyStrong, width: 140),
                  next(2),
                  next(1),
                  next(1),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Which of the ready page's copy to draw: all of it, or one of the two
/// columns of a wide portrait page (the item's status, what happens next).
enum _ReadyPart { all, status, next }

class _Ready extends ConsumerWidget {
  const _Ready({
    required this.item,
    this.wide = false,
    this.part = _ReadyPart.all,
  });

  final ReviewItem item;
  final _ReadyPart part;

  /// Beside or under the picture on a medium or expanded window: no
  /// thumbnail.
  final bool wide;

  String _when(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final posted = DateTime(
      item.postedAt.year,
      item.postedAt.month,
      item.postedAt.day,
    );
    if (!posted.isBefore(today)) return l10n.safetyReviewWhenToday;
    final date = DateFormat.MMMd(
      Localizations.localeOf(context).toString(),
    ).format(posted);
    return l10n.safetyReviewWhenEarlier(date);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final image = seedMediaImageOrNull(item.imageUrl);
    final fallback = item.story
        ? l10n.safetyReviewItemStory
        : l10n.safetyReviewItemPost;
    final title = item.title.isEmpty ? fallback : item.title;
    Widget next(IconData icon, String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Icon(icon, size: AppIconTokens.sm, color: colors.textPrimary),
        Expanded(
          child: Text(
            text,
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    );
    final status = part != _ReadyPart.next;
    final upNext = part != _ReadyPart.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (status) ...<Widget>[
          AppBannerRow(
            title: item.story
                ? l10n.safetyReviewBannerStory
                : l10n.safetyReviewBannerPost,
            message: l10n.safetyReviewBannerBody,
            icon: AppIcons.alertCircle,
            tone: BannerTone.warn,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppLayoutTokens.itemGap,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                if (!wide)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(context.appRadii.md),
                    child: SizedBox.square(
                      dimension: 56,
                      child: image == null
                          ? ColoredBox(color: colors.bgRaised)
                          : Image(
                              image: image,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s2,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        _when(context, ref),
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppLayoutTokens.blockGap,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: AppStepIndicator(
              step: item.step,
              steps: item.steps,
              label: l10n.safetyReviewStep(item.step, item.steps),
            ),
          ),
        ],
        if (upNext)
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              status ? AppLayoutTokens.sectionGap : AppSpaceTokens.s8,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s16,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    l10n.safetyReviewNext,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                ),
                next(AppIcons.eye, l10n.safetyReviewNextCheck),
                next(AppIcons.bell, l10n.safetyReviewNextNotify),
                next(AppIcons.flag, l10n.safetyReviewNextAppeal),
              ],
            ),
          ),
      ],
    );
  }
}
