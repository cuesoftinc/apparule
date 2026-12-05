import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/profile/presentation/delete_confirm_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Settings · Delete Account (Figma 68:870 iOS, 69:912 Android): the 30-day
/// grace copy, the four "What Gets Deleted" info rows and the retention note,
/// then "Delete My Account" (continues to [DeleteConfirmScreen]) and "Keep My
/// Account". [onExport] is the "Export everything first" escape hatch the
/// design does not draw. Pops with `true` once deletion is confirmed and with
/// `false` when the account is kept.
class DeleteAccountScreen extends StatelessWidget {
  const DeleteAccountScreen({required this.onExport, super.key});

  final VoidCallback onExport;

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
      title: l10n.settingsTitle,
      eyebrow: l10n.deleteAccountEyebrow,
      heading: l10n.deleteAccountHeading,
      subtitle: l10n.deleteAccountSubtitle,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(false),
      body: SingleChildScrollView(
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
            AppSpaceTokens.s20,
            AppSpaceTokens.s12,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s10,
          children: <Widget>[
            AppSectionLabel(l10n.deleteAccountListLabel),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.bgSurface,
                border: Border.all(color: colors.lineHairline),
                borderRadius: BorderRadius.circular(
                  theme.extension<AppRadii>()!.lg,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpaceTokens.s16),
                child: Column(
                  spacing: AppSpaceTokens.s16,
                  children: <Widget>[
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
                  ],
                ),
              ),
            ),
            Text(
              l10n.deleteAccountRetentionNote,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
            Center(
              child: Button(
                label: l10n.deleteSheetExportFirst,
                kind: ButtonKind.ghost,
                onPressed: () {
                  Navigator.of(context).pop(false);
                  onExport();
                },
              ),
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
