import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:material_ui/material_ui.dart';

/// F3-2: deleting your own post asks first — web sibling `DeletePostDialog`.
/// Resolves true when the author confirms.
Future<bool> showPostDeleteConfirm(BuildContext context) async {
  final confirmed = await Sheet.show<bool>(
    context,
    title: context.l10n.postDeleteTitle,
    child: const PostDeleteConfirm(),
  );
  return confirmed ?? false;
}

/// The body of the Delete Post sheet: what goes, then Delete Post and Cancel.
class PostDeleteConfirm extends StatelessWidget {
  const PostDeleteConfirm({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.postDeleteBody,
          textAlign: TextAlign.center,
          style: typography.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.postDeleteAction,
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
