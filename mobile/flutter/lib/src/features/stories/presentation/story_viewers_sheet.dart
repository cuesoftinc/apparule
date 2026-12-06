import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_row.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
  final deleted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: kModalDim,
    builder: (_) => StoryViewersSheet(item: item),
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
    final list = viewers.value;

    Widget body(double region) {
      if (viewers.hasError) {
        return _centred(
          region,
          StateMessage(
            kind: StateMessageKind.error,
            icon: LucideIcons.circleAlert,
            title: l10n.storyViewersErrorTitle,
            body: l10n.storyLoadErrorBody,
            actionLabel: l10n.homeTryAgain,
            onAction: () => ref.invalidate(storyViewersProvider(item.id)),
          ),
        );
      }
      if (list == null) {
        return Column(
          children: <Widget>[
            for (var i = 0; i < 5; i++)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  spacing: 12,
                  children: <Widget>[
                    Skeleton.block(width: 44, height: 44, round: true),
                    Expanded(child: Skeleton.block(width: 100, height: 12)),
                  ],
                ),
              ),
          ],
        );
      }
      if (list.isEmpty) {
        return _centred(
          region,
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
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '${l10n.storySeenBy(item.viewCount ?? list.length)} · '
              '${l10n.storyReactions(reactions)}',
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
          for (final v in list)
            ViewerRow(
              name: v.displayName,
              image: seedMediaImageOrNull(v.avatarAsset),
              seenAgo: l10n.storyViewedAgo(formatAgo(v.seenAt, now: now)),
              reaction: v.reaction,
              replied: v.replied,
              onPressed: v.replied
                  ? () => unawaited(_openChat(context, ref, v))
                  : () => unawaited(_openProfile(context, v)),
            ),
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
              border: Border(top: BorderSide(color: colors.lineHairline)),
            ),
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: ios ? 28 : 48,
                  child: Align(
                    alignment: ios ? Alignment.center : Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: ios ? 0 : 22),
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
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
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
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: body(box.maxHeight - 8),
                    ),
                  ),
                ),
                SizedBox(
                  height: media.padding.bottom > 24 ? media.padding.bottom : 24,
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
    final sure = await Sheet.show<bool>(
      context,
      title: l10n.storyDeleteTitle,
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.storyDeleteBody,
              textAlign: TextAlign.center,
              style: context.appType.body.copyWith(
                color: context.appColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Button(
              label: l10n.storyDeleteConfirm,
              kind: ButtonKind.destructive,
              expand: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 8),
            Button(
              label: l10n.storyDeleteCancel,
              kind: ButtonKind.quiet,
              expand: true,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (sure != true || !context.mounted) return;
    await ref.read(storyRepositoryProvider).delete(item.id);
    ref
      ..invalidate(storyGroupProvider)
      ..invalidate(ownStoryGroupProvider);
    if (context.mounted) Navigator.of(context).pop(true);
  }
}
