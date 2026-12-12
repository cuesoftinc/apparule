import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Deleting a comment asks first; resolves true when it is confirmed.
Future<bool> showCommentDeleteConfirm(BuildContext context) async {
  final confirmed = await Sheet.show<bool>(
    context,
    title: context.l10n.commentDeleteTitle,
    child: const _CommentDeleteConfirm(),
  );
  return confirmed ?? false;
}

class _CommentDeleteConfirm extends StatelessWidget {
  const _CommentDeleteConfirm();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.commentDeleteBody,
          textAlign: TextAlign.center,
          style: typography.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.commentDeleteAction,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: l10n.sheetCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
