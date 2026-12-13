import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// MI-7: unfollow always goes through a confirm sheet (prevents
/// accidental) — web sibling `UnfollowConfirmSheet`. Resolves true when
/// the user confirms.
Future<bool> showUnfollowConfirmSheet(
  BuildContext context, {
  required String username,
  ImageProvider<Object>? image,
}) {
  final l10n = context.l10n;
  return showConfirmSheet(
    context,
    title: l10n.unfollowTitle,
    body: l10n.unfollowBody,
    confirmLabel: l10n.unfollowConfirm(username),
    cancelLabel: l10n.unfollowCancel,
    lead: Avatar(name: username, image: image, size: AvatarSize.s56),
  );
}
