import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/feed/presentation/post_delete_confirm.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The PostCard ⋯ overflow sheet (design.md §3 Popover/MenuItem context
/// "PostCard ⋯ overflow (report/share)"; web sibling `PostOptionsSheet`):
/// copy link (the MI-9 copy target — the ActionRow share button owns the
/// native sheet) and the SOC-009 report flow behind it. Report is left out on
/// the signed-in account's own post, which offers Delete Post behind a
/// confirm instead. Returns whether the author was blocked
/// from the report's Sent state.
Future<bool> showPostOptionsSheet(
  BuildContext context, {
  required String postId,
  String? authorUsername,
  String? authorName,
  VoidCallback? onRequest,
  VoidCallback? onBoost,
  VoidCallback? onEditTags,
  VoidCallback? onDelete,
  VoidCallback? onNotInterested,
}) async {
  final l10n = context.l10n;
  final own =
      authorUsername != null &&
      await viewerOwns(ProviderScope.containerOf(context), authorUsername);
  if (!context.mounted) return false;
  final action = await Sheet.show<_PostOption>(
    context,
    title: l10n.postOptionsTitle,
    child: PostOptionsMenu(
      canRequest: onRequest != null,
      canBoost: onBoost != null,
      canEditTags: own && onEditTags != null,
      canDelete: own && onDelete != null,
      canReport: !own,
      canHide: !own && onNotInterested != null,
    ),
  );
  if (!context.mounted) return false;
  switch (action) {
    case _PostOption.request:
      onRequest?.call();
    case _PostOption.boost:
      onBoost?.call();
    case _PostOption.editTags:
      onEditTags?.call();
    case _PostOption.copyLink:
      await _copyPermalink(context, postId);
    case _PostOption.delete:
      if (await showPostDeleteConfirm(context)) onDelete?.call();
    case _PostOption.notInterested:
      onNotInterested?.call();
    case _PostOption.report:
      return showReportSheet(
        context,
        ReportSubject(ReportSubjectKind.post, postId),
        blockUsername: authorUsername,
        blockName: authorName,
      );
    case null:
      break;
  }
  return false;
}

/// Copies the post's permalink and confirms with the snack.
Future<void> copyPostPermalink(BuildContext context, String postId) =>
    _copyPermalink(context, postId);

/// The public permalink (web-implementation.md §4 `/p/{post_id}`).
String postPermalink(String postId) => postShareLink(postId);

Future<void> _copyPermalink(BuildContext context, String postId) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.feedShareCopied;
  await Clipboard.setData(ClipboardData(text: postPermalink(postId)));
  showAppToastOn(messenger, copied, kind: ToastKind.success);
}

enum _PostOption {
  request,
  boost,
  editTags,
  copyLink,
  notInterested,
  delete,
  report,
}

/// The rows of the ⋯ sheet; public so the goldens draw each author's menu.
class PostOptionsMenu extends StatelessWidget {
  const PostOptionsMenu({
    required this.canRequest,
    required this.canBoost,
    required this.canEditTags,
    required this.canDelete,
    required this.canReport,
    this.canHide = false,
    super.key,
  });

  final bool canRequest;
  final bool canBoost;
  final bool canEditTags;
  final bool canDelete;
  final bool canReport;
  final bool canHide;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (canRequest)
          _MenuRow(
            label: l10n.postRequestCta,
            icon: AppIcons.ruler,
            onTap: () => Navigator.of(context).pop(_PostOption.request),
          ),
        if (canBoost)
          _MenuRow(
            label: context.l10n.copy053,
            icon: AppIcons.megaphone,
            onTap: () => Navigator.of(context).pop(_PostOption.boost),
          ),
        if (canEditTags)
          _MenuRow(
            label: l10n.modelTagsEdit,
            icon: AppIcons.userPlus,
            onTap: () => Navigator.of(context).pop(_PostOption.editTags),
          ),
        _MenuRow(
          label: l10n.postOptionsCopyLink,
          icon: AppIcons.copy,
          onTap: () => Navigator.of(context).pop(_PostOption.copyLink),
        ),
        if (canHide)
          _MenuRow(
            label: l10n.postNotInterested,
            icon: AppIcons.eyeOff,
            onTap: () => Navigator.of(context).pop(_PostOption.notInterested),
          ),
        if (canReport)
          _MenuRow(
            label: l10n.postOptionsReport,
            icon: AppIcons.flag,
            destructive: true,
            onTap: () => Navigator.of(context).pop(_PostOption.report),
          ),
        if (canDelete)
          _MenuRow(
            label: l10n.postDeleteAction,
            icon: AppIcons.trash,
            destructive: true,
            onTap: () => Navigator.of(context).pop(_PostOption.delete),
          ),
      ],
    );
  }
}

/// MenuItem's mobile rows-in-Sheet variant (design.md §8.2b Popover /
/// MenuItem: "desktop popover / mobile rows-in-Sheet").
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    required this.icon,
    required this.onTap,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final tint = destructive ? colors.error : colors.text;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s4,
            vertical: AppSpaceTokens.s14,
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: AppIconTokens.sm, color: tint),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Text(
                  label,
                  style: typography.body14.copyWith(color: tint),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
