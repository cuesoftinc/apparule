import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart'
    show nearEnd;
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/person_row_skeleton.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the Figma `Story Viewers` sheet (547:48922 iOS, 560:13699 Android)
/// over the story [item]: the grabber, "Viewers", the Seen by line, a row per
/// viewer newest first (a heart for a reaction, Replied opening the chat) and
/// "Delete This Story". Only the author reaches it. Resolves true when the
/// story was deleted.
Future<bool> showStoryViewersSheet(
  BuildContext context, {
  required StoryItem item,
}) async {
  // From medium windows up it is a centred card on the window-wide host.
  if (!context.windowClass.isCompact) {
    final deleted = await showGeneralDialog<bool>(
      context: ModalHost.contextFor(context),
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: kModalDim,
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, animation, secondaryAnimation) => Material(
        type: MaterialType.transparency,
        child: StoryViewersSheet(item: item),
      ),
    );
    return deleted ?? false;
  }
  final deleted = await Sheet.showBuilt<bool>(
    context,
    (_) => StoryViewersSheet(item: item),
  );
  return deleted ?? false;
}

/// The sheet body; see [showStoryViewersSheet].
class StoryViewersSheet extends ConsumerWidget {
  const StoryViewersSheet({required this.item, this.platform, super.key});

  final StoryItem item;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final media = MediaQuery.of(context);
    final viewers = ref.watch(storyViewersProvider(item.id));
    final now = ref.read(clockProvider)();
    final fixed = ios ? 560.0 : 579.0;
    final height = fixed < media.size.height * 0.85
        ? fixed
        : media.size.height * 0.85;
    final page = viewers.value;
    final list = page?.items;
    final notifier = ref.read(storyViewersProvider(item.id).notifier);

    final card = context.windowClass.hasRail;

    Widget body(double region) {
      Widget centred(Widget child) => card ? child : _centred(region, child);
      if (viewers.hasError) {
        return centred(
          StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.storyViewersErrorTitle,
            body: l10n.storyLoadErrorBody,
            actionLabel: l10n.homeTryAgain,
            onAction: () => ref.invalidate(storyViewersProvider(item.id)),
          ),
        );
      }
      if (list == null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
              child: SkeletonText(style: type.caption, width: 160),
            ),
            for (var i = 0; i < 5; i++) const PersonRowSkeleton(chip: false),
          ],
        );
      }
      if (list.isEmpty && !page!.hasMore) {
        return centred(
          StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.eye,
            title: l10n.storyViewersEmptyTitle,
            body: l10n.storyViewersEmptyBody,
          ),
        );
      }
      final reactions = list.where((v) => v.reaction != null).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
            child: Text(
              '${l10n.storySeenBy(item.viewCount ?? list.length)} · '
              '${l10n.storyReactions(reactions)}',
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
          for (final v in list)
            PersonRow(
              name: v.displayName,
              image: seedMediaImageOrNull(
                v.avatarAsset,
                width: ImageWidth.avatar,
              ),
              meta: l10n.storyViewedAgo(formatAgo(v.seenAt, now: now)),
              divider: true,
              horizontalInset: 0,
              trailing: v.replied || v.reaction != null
                  ? _ViewerTrailing(
                      replied: v.replied,
                      reacted: v.reaction != null,
                    )
                  : null,
              onPressed: v.replied
                  ? () => unawaited(_openChat(context, ref, v))
                  : () => unawaited(_openProfile(context, v)),
            ),
          if (page!.loadMoreError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
              child: Center(
                child: Button(
                  label: l10n.homeTryAgain,
                  kind: ButtonKind.secondary,
                  size: ButtonSize.sm,
                  onPressed: notifier.retry,
                ),
              ),
            )
          else if (page.loadingMore)
            const PersonRowSkeleton(chip: false),
          MenuItem(
            icon: AppIcons.close,
            label: l10n.storyDelete,
            kind: MenuItemKind.destructive,
            dense: true,
            onPressed: () => unawaited(_confirmDelete(context, ref)),
          ),
        ],
      );
    }

    if (card) {
      return _ViewersCard(
        title: l10n.storyViewersTitle,
        onNearEnd: () => unawaited(Future<void>.microtask(notifier.loadMore)),
        child: body(0),
      );
    }
    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(context.appRadii.xl),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.bgSurface,
              border: rowHairline(colors, top: true),
            ),
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: ios ? AppSpaceTokens.s28 : 48,
                  child: Align(
                    alignment: ios ? Alignment.center : Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: ios ? 0 : AppSpaceTokens.s24,
                      ),
                      child: Container(
                        width: ios ? 36 : AppSpaceTokens.s32,
                        height: ios ? 5 : AppSpaceTokens.s4,
                        decoration: BoxDecoration(
                          color: colors.lineStrong,
                          borderRadius: BorderRadius.circular(
                            context.appRadii.full,
                          ),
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
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      l10n.storyViewersTitle,
                      textAlign: TextAlign.center,
                      style: type.heading.copyWith(color: colors.textPrimary),
                    ),
                  ),
                ),
                Expanded(
                  child: _NearEnd(
                    onNearEnd: () =>
                        unawaited(Future<void>.microtask(notifier.loadMore)),
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppLayoutTokens.pageMargin,
                          vertical: AppSpaceTokens.s4,
                        ),
                        child: body(box.maxHeight - AppSpaceTokens.s8),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: media.padding.bottom > AppSpaceTokens.s24
                      ? media.padding.bottom
                      : AppSpaceTokens.s24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [child] centred in the sheet's content region (the Figma `Content`),
  /// [region] tall.
  Widget _centred(double region, Widget child) => SizedBox(
    height: region,
    child: Center(child: child),
  );

  Future<void> _openProfile(BuildContext context, StoryViewer viewer) =>
      PublicProfileRoute(username: viewer.username).push<void>(context);

  Future<void> _openChat(
    BuildContext context,
    WidgetRef ref,
    StoryViewer viewer,
  ) async {
    final conversation = await ref.read(conversationRepositoryProvider).create(
      <String>[viewer.username],
    );
    if (!context.mounted) return;
    Navigator.of(context).pop();
    await ChatRoute(id: conversation.id).push<void>(context);
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final sure = await showConfirmSheet(
      context,
      title: l10n.storyDeleteTitle,
      body: l10n.storyDeleteBody,
      confirmLabel: l10n.storyDeleteConfirm,
      cancelLabel: l10n.storyDeleteCancel,
    );
    if (!sure || !context.mounted) return;
    await ref.read(storyRepositoryProvider).delete(item.id);
    storiesChanged(ref.invalidate);
    if (context.mounted) Navigator.of(context).pop(true);
  }
}

/// The iPad Viewers card (Figma Viewers Sheet): centred on the window, every
/// corner 20, no grabber, the title on the head (a drag down on it
/// dismisses), sized to its content up to 85% of the window height.
class _ViewersCard extends StatefulWidget {
  const _ViewersCard({
    required this.title,
    required this.child,
    required this.onNearEnd,
  });

  final String title;
  final Widget child;
  final VoidCallback onNearEnd;

  @override
  State<_ViewersCard> createState() => _ViewersCardState();
}

class _ViewersCardState extends State<_ViewersCard> {
  double _drag = 0;

  void _update(DragUpdateDetails details) =>
      setState(() => _drag = math.max(0, _drag + details.delta.dy));

  void _end(DragEndDetails details) {
    if (_drag > 120 || (details.primaryVelocity ?? 0) > 700) {
      Navigator.of(context).pop();
    } else {
      setState(() => _drag = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final media = MediaQuery.of(context);
    final radius = BorderRadius.circular(context.appRadii.xl);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Center(
        child: Transform.translate(
          offset: Offset(0, _drag),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: sheetCardWidth(media.size),
              maxHeight: media.size.height * 0.85,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: ColoredBox(
                color: colors.bgSurface,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: _update,
                      onVerticalDragEnd: _end,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppLayoutTokens.pageMargin,
                          vertical: AppSpaceTokens.s8,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: type.heading.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: _NearEnd(
                        onNearEnd: widget.onNearEnd,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                            AppLayoutTokens.pageMargin,
                            AppSpaceTokens.s4,
                            AppLayoutTokens.pageMargin,
                            0,
                          ),
                          child: widget.child,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s4),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the next page of the viewers one screen before the end of the
/// list's scroll, and again as the list grows while still near it.
class _NearEnd extends StatelessWidget {
  const _NearEnd({required this.onNearEnd, required this.child});

  final VoidCallback onNearEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0 && nearEnd(n.metrics)) onNearEnd();
          return false;
        },
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            if (n.depth == 0 && nearEnd(n.metrics)) onNearEnd();
            return false;
          },
          child: child,
        ),
      );
}

/// The trailing marks of a viewer: the Replied tag and the reaction heart.
class _ViewerTrailing extends StatelessWidget {
  const _ViewerTrailing({required this.replied, required this.reacted});

  final bool replied;
  final bool reacted;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        if (replied)
          Container(
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: BorderRadius.circular(context.appRadii.full),
            ),
            child: Text(
              context.l10n.uiBReplied,
              style: context.appType.label.copyWith(
                color: colors.accentPressed,
              ),
            ),
          ),
        if (reacted)
          Icon(
            AppIcons.heart,
            size: AppIconTokens.sm,
            color: colors.accentDefault,
          ),
      ],
    );
  }
}
