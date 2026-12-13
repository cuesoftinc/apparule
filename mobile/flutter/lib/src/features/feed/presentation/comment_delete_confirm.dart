import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Deleting a comment asks first; resolves true when it is confirmed.
Future<bool> showCommentDeleteConfirm(BuildContext context) {
  final l10n = context.l10n;
  return showConfirmSheet(
    context,
    title: l10n.commentDeleteTitle,
    body: l10n.commentDeleteBody,
    confirmLabel: l10n.commentDeleteAction,
  );
}
