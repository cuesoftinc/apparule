import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/profile/presentation/delete_confirm_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Settings · Delete Account (Figma 68:870 iOS, 69:912 Android): the 30-day
/// grace copy, the "What Gets Deleted" label over four flat info rows and the
/// retention note on the Ground, then "Delete My Account" (continues to
/// [DeleteConfirmScreen]) and "Keep My Account". Pops with `true` once
/// deletion is confirmed and with `false` when the account is kept. Export
/// stays one step back, on Account and Data. The account loads first: Loading
/// draws four skeleton rows with "Delete My Account" off (693:24952), Error
/// says "Couldn’t load your account" with Try Again and only "Keep My Account"
/// left (693:25026).
class DeleteAccountScreen extends ConsumerWidget {
  const DeleteAccountScreen({super.key});

  Future<void> _continue(BuildContext context) async {
    final navigator = Navigator.of(context);
    final confirmed = await navigator.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const DeleteConfirmScreen()),
    );
    if (confirmed != null && navigator.mounted) navigator.pop(confirmed);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final account = ref.watch(settingsViewModelProvider);
    final failed = account.hasError && !account.hasValue;
    final loading = !failed && account.isLoading && !account.hasValue;

    final list = <Widget>[
      Semantics(
        header: true,
        child: Text(
          l10n.deleteAccountListLabel,
          style: typography.label.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ),
      if (loading)
        for (var i = 0; i < 4; i++) const _SkeletonRow()
      else ...<Widget>[
        AppInfoRow(
          icon: AppIcons.user,
          title: l10n.deleteAccountProfileTitle,
          detail: l10n.deleteAccountProfileDetail,
        ),
        AppInfoRow(
          icon: AppIcons.image,
          title: l10n.deleteAccountPhotosTitle,
          detail: l10n.deleteAccountPhotosDetail,
        ),
        AppInfoRow(
          icon: AppIcons.heart,
          title: l10n.deleteAccountActivityTitle,
          detail: l10n.deleteAccountActivityDetail,
        ),
        AppInfoRow(
          icon: AppIcons.bag,
          title: l10n.deleteAccountWishTitle,
          detail: l10n.deleteAccountWishDetail,
        ),
      ],
      Text(
        l10n.deleteAccountRetentionNote,
        style: typography.caption.copyWith(
          color: colors.textSecondary,
        ),
      ),
    ];
    final actions = <Widget>[
      if (!failed)
        Button(
          label: l10n.deleteAccountDelete,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: loading ? null : () => _continue(context),
        ),
      Button(
        label: l10n.deleteAccountKeep,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: () => Navigator.of(context).pop(false),
      ),
    ];
    // An iPad window: the page beside the account's own photo (C84).
    if (isYouFormWide(context)) {
      return YouFormPage(
        media: switch (account.value) {
          final profile? => YouAccountMedia(
            name: profile.displayName,
            username: profile.username,
            image: seedMediaImageOrNull(profile.avatarUrl),
          ),
          null => const SizedBox.expand(),
        },
        title: l10n.deleteAccountHeading,
        backLabel: l10n.settingsBack,
        onBack: () => Navigator.of(context).pop(false),
        lead: AppPageLead(subtitle: l10n.deleteAccountSubtitle),
        fields: failed
            ? StateMessage(
                kind: StateMessageKind.error,
                icon: AppIcons.alertCircle,
                title: l10n.deleteAccountLoadFailedTitle,
                body: l10n.deleteAccountLoadFailedBody,
                actionLabel: l10n.settingsLoadFailedRetry,
                onAction: () => ref.invalidate(settingsViewModelProvider),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpaceTokens.s8,
                children: list,
              ),
        actions: actions,
      );
    }

    return AppHeaderPage(
      heading: l10n.deleteAccountHeading,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(false),
      body: failed
          ? Center(
              child: StateMessage(
                kind: StateMessageKind.error,
                icon: AppIcons.alertCircle,
                title: l10n.deleteAccountLoadFailedTitle,
                body: l10n.deleteAccountLoadFailedBody,
                actionLabel: l10n.settingsLoadFailedRetry,
                onAction: () => ref.invalidate(settingsViewModelProvider),
              ),
            )
          : SingleChildScrollView(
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
                    style: typography.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  ...list,
                ],
              ),
            ),
      actions: actions,
    );
  }
}

/// One row of the loading list: a round mark and a bar, as the loaded row.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 54,
    child: Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Skeleton.block(width: 22, height: 22, round: true),
        Skeleton.block(width: 190, height: 12, radius: 6),
      ],
    ),
  );
}
