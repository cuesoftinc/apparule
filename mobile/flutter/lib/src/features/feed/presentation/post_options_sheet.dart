import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The PostCard ⋯ overflow sheet (design.md §3 Popover/MenuItem context
/// "PostCard ⋯ overflow (report/share)"; web sibling `PostOptionsSheet`):
/// copy link (the MI-9 copy target — the ActionRow share button owns the
/// native sheet) and the SOC-009 report flow behind it. Report is left out on
/// the signed-in account's own post. Returns whether the author was blocked
/// from the report's Sent state.
Future<bool> showPostOptionsSheet(
  BuildContext context, {
  required String postId,
  String? authorUsername,
  String? authorName,
  VoidCallback? onRequest,
  VoidCallback? onBoost,
}) async {
  final l10n = context.l10n;
  final own =
      authorUsername != null &&
      await viewerOwns(ProviderScope.containerOf(context), authorUsername);
  if (!context.mounted) return false;
  final action = await Sheet.show<_PostOption>(
    context,
    title: l10n.postOptionsTitle,
    child: _OptionsMenu(
      canRequest: onRequest != null,
      canBoost: onBoost != null,
      canReport: !own,
    ),
  );
  if (!context.mounted) return false;
  switch (action) {
    case _PostOption.request:
      onRequest?.call();
    case _PostOption.boost:
      onBoost?.call();
    case _PostOption.copyLink:
      await _copyPermalink(context, postId);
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
String postPermalink(String postId) => 'https://apparule.cuesoft.io/p/$postId';

Future<void> _copyPermalink(BuildContext context, String postId) async {
  final messenger = ScaffoldMessenger.of(context);
  final copied = context.l10n.feedShareCopied;
  await Clipboard.setData(ClipboardData(text: postPermalink(postId)));
  showAppToastOn(messenger, copied, kind: ToastKind.success);
}

enum _PostOption { request, boost, copyLink, report }

class _OptionsMenu extends StatelessWidget {
  const _OptionsMenu({
    required this.canRequest,
    required this.canBoost,
    required this.canReport,
  });

  final bool canRequest;
  final bool canBoost;
  final bool canReport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (canRequest)
          MenuItem(
            label: l10n.postRequestCta,
            icon: LucideIcons.ruler,
            onPressed: () => Navigator.of(context).pop(_PostOption.request),
          ),
        if (canBoost)
          MenuItem(
            label: l10n.postOptionsBoost,
            icon: LucideIcons.megaphone,
            onPressed: () => Navigator.of(context).pop(_PostOption.boost),
          ),
        MenuItem(
          label: l10n.postOptionsCopyLink,
          icon: LucideIcons.copy,
          onPressed: () => Navigator.of(context).pop(_PostOption.copyLink),
        ),
        if (canReport)
          MenuItem(
            label: l10n.postOptionsReport,
            icon: LucideIcons.flag,
            kind: MenuItemKind.destructive,
            onPressed: () => Navigator.of(context).pop(_PostOption.report),
          ),
      ],
    );
  }
}
