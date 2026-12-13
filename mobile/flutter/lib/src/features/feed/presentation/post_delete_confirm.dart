import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// F3-2: deleting your own post asks first — web sibling `DeletePostDialog`.
/// Resolves true when the author confirms.
Future<bool> showPostDeleteConfirm(BuildContext context) {
  final l10n = context.l10n;
  return showConfirmSheet(
    context,
    title: l10n.postDeleteTitle,
    body: l10n.postDeleteBody,
    confirmLabel: l10n.postDeleteAction,
  );
}
