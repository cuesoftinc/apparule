import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/feed/data/first_save_flag.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/feed/presentation/send_to_sheet.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The MI-3 save path shared by C2 and C4: the toggle through the façade
/// inside `runAction`, then — on a SUCCESSFUL first-ever save — the
/// "Saved to your looks" toast (a failed save must never claim one).
Future<void> toggleSaveWithFirstSaveToast(
  BuildContext context,
  WidgetRef ref, {
  required Post post,
  required bool wasSaved,
}) async {
  final ok = await runAction(
    context,
    () => ref
        .read(engagementActionsProvider.notifier)
        .setSaved(post, on: !wasSaved),
  );
  if (ok && context.mounted) {
    await maybeShowFirstSaveToast(context, ref, wasSaved: wasSaved);
  }
}

/// MI-3: the first-ever save shows "Saved to your looks" with a View
/// action into the profile's saved looks (web `FeedView`/`first-save.ts`
/// parity — once per install, gated behind the persisted flag).
Future<void> maybeShowFirstSaveToast(
  BuildContext context,
  WidgetRef ref, {
  required bool wasSaved,
}) async {
  // Pre-toggle saved means this tap UN-saved — no toast (web parity).
  if (wasSaved) return;
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  final claimed = await ref.read(firstSaveFlagProvider.notifier).claim();
  if (!claimed) return;
  showAppToastOn(
    messenger,
    l10n.feedFirstSaveToast,
    kind: ToastKind.success,
    actionLabel: l10n.feedFirstSaveView,
    onAction: () => router.go(const ProfileRoute().location),
  );
}

/// MI-9 share, C80 shape: the paper plane opens Send To, the in-app picker
/// with the post's designer pinned first, which sends the post as a card in
/// each chosen person's chat; Share Link, Share Link + My Measurements
/// (body data never rides a share by default) and Report Post stay below for
/// outside apps. Environments without a platform share sheet (widget tests,
/// desktop hosts) degrade to the clipboard-copy idiom with its confirmation
/// snack. True when the viewer blocked the author from Report, so the caller
/// ends it the way a direct Block ends.
Future<bool> sharePostLink(
  BuildContext context,
  WidgetRef ref,
  String postId, {
  String? authorUsername,
  String? authorName,
  String? authorAvatar,
  String? authorCity,
}) async {
  final container = ProviderScope.containerOf(context);
  var designer = authorUsername == null
      ? null
      : MessagePerson(
          username: authorUsername,
          displayName: authorName ?? authorUsername,
          city: authorCity ?? '',
          avatarAsset: authorAvatar ?? '',
          isDesigner: true,
        );
  if (designer == null) {
    try {
      final post = await ref.read(postRepositoryProvider).post(postId);
      designer = MessagePerson(
        username: post.designer.username,
        displayName: post.designer.displayName,
        city: post.designer.locality ?? '',
        avatarAsset: post.designer.avatarUrl ?? '',
        isDesigner: true,
      );
    } on Object {
      // the designer cannot be read: nobody is pinned
    }
  }
  if (!context.mounted) return false;
  return showSendToSheet(
    context,
    ref,
    ShareTarget(id: postId, link: postPermalink(postId), designer: designer),
    onShared: () =>
        container.read(engagementActionsProvider.notifier).countShare(postId),
  );
}
