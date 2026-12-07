import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The PostCard ⋯ overflow sheet (design.md §3 Popover/MenuItem context
/// "PostCard ⋯ overflow (report/share)"; web sibling `PostOptionsSheet`):
/// copy link (the MI-9 copy target — the ActionRow share button owns the
/// native sheet) and the SOC-009 report flow behind it.
Future<void> showPostOptionsSheet(
  BuildContext context, {
  required String postId,
  String? authorUsername,
  String? authorName,
  VoidCallback? onRequest,
  VoidCallback? onBoost,
}) async {
  final l10n = context.l10n;
  final action = await Sheet.show<_PostOption>(
    context,
    title: l10n.postOptionsTitle,
    child: _OptionsMenu(
      canRequest: onRequest != null,
      canBoost: onBoost != null,
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case _PostOption.request:
      onRequest?.call();
    case _PostOption.boost:
      onBoost?.call();
    case _PostOption.copyLink:
      await _copyPermalink(context, postId);
    case _PostOption.report:
      await showReportSheet(
        context,
        ReportSubject(ReportSubjectKind.post, postId),
        blockUsername: authorUsername,
        blockName: authorName,
      );
    case null:
      break;
  }
}

/// Copies the post's permalink and confirms with the snack.
Future<void> copyPostPermalink(BuildContext context, String postId) =>
    _copyPermalink(context, postId);

/// The public permalink (web-implementation.md §4 `/p/{post_id}`).
String postPermalink(String postId) => 'https://apparule.cuesoft.io/p/$postId';

Future<void> _copyPermalink(BuildContext context, String postId) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.feedShareCopied;
  await Clipboard.setData(ClipboardData(text: postPermalink(postId)));
  showAppToastOn(messenger, copied, kind: ToastKind.success);
}

enum _PostOption { request, boost, copyLink, report }

class _OptionsMenu extends StatelessWidget {
  const _OptionsMenu({required this.canRequest, required this.canBoost});

  final bool canRequest;
  final bool canBoost;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (canRequest)
          _MenuRow(
            label: l10n.postRequestCta,
            icon: LucideIcons.ruler,
            onTap: () => Navigator.of(context).pop(_PostOption.request),
          ),
        if (canBoost)
          _MenuRow(
            label: 'Boost Post',
            icon: LucideIcons.megaphone,
            onTap: () => Navigator.of(context).pop(_PostOption.boost),
          ),
        _MenuRow(
          label: l10n.postOptionsCopyLink,
          icon: LucideIcons.copy,
          onTap: () => Navigator.of(context).pop(_PostOption.copyLink),
        ),
        _MenuRow(
          label: l10n.postOptionsReport,
          icon: LucideIcons.flag,
          destructive: true,
          onTap: () => Navigator.of(context).pop(_PostOption.report),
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
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: tint),
              const SizedBox(width: 12),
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
