import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/feed/data/first_save_flag.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The MI-3 save path shared by C2 and C4: the toggle through the façade
/// inside `runAction`, then — on a SUCCESSFUL first-ever save — the
/// "Saved to your looks" toast (a failed save must never claim one).
Future<void> toggleSaveWithFirstSaveToast(
  BuildContext context,
  WidgetRef ref, {
  required String postId,
  required bool wasSaved,
}) async {
  final ok = await runAction(
    context,
    () => ref.read(engagementActionsProvider.notifier).toggleSave(postId),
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

/// MI-9 share, A-11 shape: a two-option sheet — the public permalink
/// (web-implementation.md §4 `/p/{post_id}`) alone, or with the latest
/// measurements as text for make-me-this-style requests (body data
/// never rides a share by default). Each option goes through the
/// platform share sheet; environments without one (widget tests,
/// desktop hosts) degrade to the clipboard-copy idiom with its
/// confirmation snack. True when the viewer blocked the author from the
/// card's Report, so the caller ends it the way a direct Block ends.
Future<bool> sharePostLink(
  BuildContext context,
  WidgetRef ref,
  String postId, {
  String? authorUsername,
  String? authorName,
}) async {
  if (!context.windowClass.isCompact) {
    return _shareCard(
      context,
      ref,
      postId,
      authorUsername: authorUsername,
      authorName: authorName,
    );
  }
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final colors = theme.extension<AppColors>()!;
  final radii = theme.extension<AppRadii>()!;
  final typography = theme.extension<AppTypography>()!;
  final ios = AppPlatform.resolve(context).isIos;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: kModalDim,
    backgroundColor: colors.bgSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(radii.xl)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Figma Sheet handle row: iOS 28 high with a 36 x 5 grabber,
            // Android 48 high with a 32 x 4 drag handle.
            SizedBox(
              height: ios ? 28 : 48,
              child: Center(
                child: Container(
                  width: ios ? 36 : 32,
                  height: ios ? 5 : 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(radii.full),
                  ),
                ),
              ),
            ),
            Button(
              label: l10n.shareLinkOnly,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                unawaited(
                  ref
                      .read(engagementActionsProvider.notifier)
                      .countShare(postId),
                );
                unawaited(
                  _share(context, postPermalink(postId), l10n.feedShareCopied),
                );
              },
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Button(
              label: l10n.shareLinkWithMeasurements,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                unawaited(
                  ref
                      .read(engagementActionsProvider.notifier)
                      .countShare(postId),
                );
                unawaited(_shareWithMeasurements(context, ref, postId));
              },
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Text(
              l10n.shareWithMeasurementsHint,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    ),
  );
  return false;
}

enum _ShareChoice { message, copyLink, measurements, report }

/// The iPad Share Sheet Card (Figma "Share Look"): Send in Message, Copy
/// Link and Report as 48 high rows on a frosted card; Share Link + My
/// Measurements keeps the capability the phone sheet has. Send in Message
/// goes through the platform share sheet, whose Messages target sends the
/// link.
Future<bool> _shareCard(
  BuildContext context,
  WidgetRef ref,
  String postId, {
  String? authorUsername,
  String? authorName,
}) async {
  final l10n = context.l10n;
  final own =
      authorUsername != null &&
      await viewerOwns(ProviderScope.containerOf(context), authorUsername);
  if (!context.mounted) return false;
  final choice = await Sheet.show<_ShareChoice>(
    context,
    title: l10n.shareLookTitle,
    glass: true,
    bodyPadding: EdgeInsets.zero,
    child: Builder(
      builder: (context) {
        void pick(_ShareChoice choice) => Navigator.of(context).pop(choice);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MenuItem(
              dense: true,
              icon: LucideIcons.send,
              label: l10n.shareSendInMessage,
              onPressed: () => pick(_ShareChoice.message),
            ),
            MenuItem(
              dense: true,
              icon: LucideIcons.link,
              label: l10n.postOptionsCopyLink,
              onPressed: () => pick(_ShareChoice.copyLink),
            ),
            MenuItem(
              dense: true,
              icon: LucideIcons.ruler,
              label: l10n.shareLinkWithMeasurements,
              onPressed: () => pick(_ShareChoice.measurements),
            ),
            if (!own)
              MenuItem(
                dense: true,
                icon: LucideIcons.flag,
                label: l10n.shareReport,
                kind: MenuItemKind.destructive,
                onPressed: () => pick(_ShareChoice.report),
              ),
          ],
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return false;
  switch (choice) {
    case _ShareChoice.message:
      unawaited(
        ref.read(engagementActionsProvider.notifier).countShare(postId),
      );
      await _share(context, postPermalink(postId), l10n.feedShareCopied);
    case _ShareChoice.copyLink:
      await copyPostPermalink(context, postId);
    case _ShareChoice.measurements:
      unawaited(
        ref.read(engagementActionsProvider.notifier).countShare(postId),
      );
      await _shareWithMeasurements(context, ref, postId);
    case _ShareChoice.report:
      return showReportSheet(
        context,
        ReportSubject(ReportSubjectKind.post, postId),
        blockUsername: authorUsername,
        blockName: authorName,
      );
  }
  return false;
}

Future<void> _share(
  BuildContext context,
  String text,
  String copiedSnack,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final origin = shareOrigin(context);
  try {
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: origin),
    );
  } on Object {
    await Clipboard.setData(ClipboardData(text: text));
    showAppToastOn(messenger, copiedSnack, kind: ToastKind.success);
  }
}

Future<void> _shareWithMeasurements(
  BuildContext context,
  WidgetRef ref,
  String postId,
) async {
  final copied = context.l10n.feedShareCopiedWithMeasurements;
  var text = postPermalink(postId);
  try {
    final sessions = await ref
        .read(measurementRepositoryProvider)
        .vaultSessions();
    final latest = latestMeasurements(sessions);
    if (latest.isNotEmpty) {
      text = '$text\n\n${measurementsShareText(latest)}';
    }
  } on Object {
    // vault unavailable — share the link alone
  }
  if (!context.mounted) return;
  await _share(context, text, copied);
}
