import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 sub-screen — Account & data: the sign-in identity block, export-first
/// ("Download my data"), and the danger ladder: a quiet-danger row opens the
/// two-screen Delete Account flow ([DeleteAccountScreen], then the typed
/// DELETE confirm), whose confirm is the only filled destructive control.
/// Log out is pinned at the foot. The B4 rights links resolve to this screen.
class AccountDataScreen extends ConsumerStatefulWidget {
  const AccountDataScreen({super.key});

  @override
  ConsumerState<AccountDataScreen> createState() => _AccountDataScreenState();
}

class _AccountDataScreenState extends ConsumerState<AccountDataScreen> {
  bool _exporting = false;

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      await ref.read(settingsViewModelProvider.notifier).exportData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.accountDataExportQueued)),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _armDelete() async {
    final confirmed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DeleteAccountScreen(onExport: _export),
      ),
    );
    if (confirmed ?? false) {
      if (!mounted) return;
      final l10n = context.l10n;
      String message;
      try {
        await ref.read(settingsViewModelProvider.notifier).requestDeletion();
        message = l10n.accountDataDeletionRequested;
      } on Object {
        // The API refuses while orders are open.
        message = l10n.accountDataDeletionFailed;
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);
    final profile = state.value;

    return AppHeaderPage(
      title: l10n.settingsTitle,
      heading: l10n.settingsAccountDataRow,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value?) => _AccountDataBody(
          profile: value,
          exporting: _exporting,
          onExport: _export,
          onDelete: _armDelete,
        ),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(settingsViewModelProvider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      actions: <Widget>[
        if (profile != null)
          Button(
            label: l10n.accountDataLogOut,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: () =>
                ref.read(settingsViewModelProvider.notifier).signOut(),
          ),
      ],
    );
  }
}

class _AccountDataBody extends StatelessWidget {
  const _AccountDataBody({
    required this.profile,
    required this.exporting,
    required this.onExport,
    required this.onDelete,
  });

  final Profile profile;
  final bool exporting;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    Widget helper(String text) => Text(
      text,
      style: typography.caption.copyWith(color: colors.textSecondary),
    );

    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
        ),
      ),
      children: <Widget>[
        if (profile.deletionPending) ...<Widget>[
          AppBanner(
            tone: BannerTone.warn,
            message: l10n.settingsDeletionPendingBanner,
          ),
          const SizedBox(height: AppSpaceTokens.s20),
        ],
        AppSectionLabel(switch (profile.signInMethod) {
          SignInMethod.google => l10n.accountDataSignedInWithGoogle,
          SignInMethod.apple => l10n.accountDataSignedInWithApple,
          SignInMethod.emailCode => l10n.accountDataSignedInWithEmailCode,
          null => l10n.accountDataSignedIn,
        }),
        const SizedBox(height: AppSpaceTokens.s10),
        AppListGroup(children: <Widget>[AppListRow(title: profile.email)]),
        const SizedBox(height: AppSpaceTokens.s24),
        AppSectionLabel(l10n.accountDataYourData),
        const SizedBox(height: AppSpaceTokens.s10),
        Button(
          label: l10n.accountDataDownload,
          kind: ButtonKind.secondary,
          expand: true,
          loading: exporting,
          onPressed: onExport,
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        helper(l10n.accountDataDownloadHelper),
        const SizedBox(height: AppSpaceTokens.s24),
        AppSectionLabel(l10n.accountDataDangerZone, color: colors.stateDanger),
        const SizedBox(height: AppSpaceTokens.s10),
        Button(
          label: l10n.accountDataDelete,
          kind: ButtonKind.quietDanger,
          expand: true,
          onPressed: profile.deletionPending ? null : onDelete,
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        helper(l10n.accountDataDeleteHelper),
      ],
    );
  }
}
