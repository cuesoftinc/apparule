import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/profile/presentation/delete_confirm_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Settings · Delete Account (Figma 68:870 iOS, 69:912 Android): the 30-day
/// grace copy, the "What Gets Deleted" label over four flat info rows and the
/// retention note on the Ground, then "Delete My Account" (continues to
/// [DeleteConfirmScreen]) and "Keep My Account". Pops with `true` once
/// deletion is confirmed and with `false` when the account is kept. Export
/// stays one step back, on Account and Data.
class DeleteAccountScreen extends StatelessWidget {
  const DeleteAccountScreen({super.key});

  Future<void> _continue(BuildContext context) async {
    final navigator = Navigator.of(context);
    final confirmed = await navigator.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const DeleteConfirmScreen()),
    );
    if (confirmed != null && navigator.mounted) navigator.pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return AppHeaderPage(
      heading: l10n.deleteAccountHeading,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(false),
      body: SingleChildScrollView(
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s12,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Text(
              l10n.deleteAccountSubtitle,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.deleteAccountListLabel,
                  style: typography.label.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
            AppInfoRow(
              icon: AppIcons.user,
              title: l10n.deleteAccountProfileTitle,
              detail: l10n.deleteAccountProfileDetail,
            ),
            AppInfoRow(
              icon: AppIcons.shirt,
              title: l10n.deleteAccountPhotosTitle,
              detail: l10n.deleteAccountPhotosDetail,
            ),
            AppInfoRow(
              icon: AppIcons.bookmark,
              title: l10n.deleteAccountActivityTitle,
              detail: l10n.deleteAccountActivityDetail,
            ),
            AppInfoRow(
              icon: AppIcons.bag,
              title: l10n.deleteAccountWishTitle,
              detail: l10n.deleteAccountWishDetail,
            ),
            Text(
              l10n.deleteAccountRetentionNote,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        Button(
          label: l10n.deleteAccountDelete,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: () => _continue(context),
        ),
        Button(
          label: l10n.deleteAccountKeep,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
