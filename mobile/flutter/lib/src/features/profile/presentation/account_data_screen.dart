import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 sub-screen — Account and Data (Figma 562:21486): flat rows for Download
/// My Data, Measurement Vault, Connected Accounts (the sign-in method and
/// email) and Privacy and Consent under Your Data, and a danger-ink Delete
/// Account row under Delete that opens the two-screen delete flow
/// ([DeleteAccountScreen], then the typed DELETE confirm). The B4 rights
/// links resolve to this screen.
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
        showAppToast(
          context,
          context.l10n.accountDataExportQueued,
          kind: ToastKind.success,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _armDelete() async {
    final confirmed = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute<bool>(builder: (_) => const DeleteAccountScreen()),
        );
    if ((confirmed ?? false) && mounted) {
      showAppToast(
        context,
        context.l10n.accountDataDeletionRequested,
        kind: ToastKind.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppScreen(
      surface: true,
      heading: l10n.settingsAccountDataRow,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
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
        AsyncError() => Center(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.settingsLoadFailedTitle,
            body: l10n.settingsLoadFailedBody,
            actionLabel: l10n.settingsLoadFailedRetry,
            onAction: () => ref.invalidate(settingsViewModelProvider),
          ),
        ),
        _ => AppFlatListSkeleton(items: _loadingItems()),
      },
    );
  }
}

class _AccountDataBody extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        if (profile.deletionPending)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
            ),
            child: AppBanner(
              tone: BannerTone.warn,
              message: l10n.settingsDeletionPendingBanner,
            ),
          ),
        AppSectionHead(l10n.accountDataYourData),
        AppFlatRow(
          icon: AppIcons.messages,
          title: l10n.accountDataDownload,
          detail: exporting
              ? l10n.accountDataDownloadBusy
              : l10n.accountDataDownloadMeta,
          onPressed: exporting ? null : onExport,
        ),
        AppFlatRow(
          icon: AppIcons.ruler,
          title: l10n.accountDataVaultRow,
          detail: l10n.accountDataVaultMeta,
          onPressed: () => const VaultRoute().push<void>(context),
        ),
        AppFlatRow(
          icon: AppIcons.link,
          title: l10n.accountDataConnectedRow,
          detail: profile.email,
          value: switch (profile.signInMethod) {
            SignInMethod.google => l10n.accountDataMethodGoogle,
            SignInMethod.apple => l10n.accountDataMethodApple,
            SignInMethod.emailCode => l10n.accountDataMethodEmail,
            null => null,
          },
          chevron: false,
        ),
        AppFlatRow(
          icon: AppIcons.shieldCheck,
          title: l10n.settingsPrivacyRow,
          detail: l10n.settingsPrivacyRowMeta,
          onPressed: () => openSettingsPage(
            context,
            ref,
            SettingsPage.privacy,
            const PrivacySettingsRoute(),
          ),
        ),
        AppFlatRow(
          icon: AppIcons.ruler,
          title: l10n.settingsMeasurementSharing,
          detail: l10n.settingsMeasurementSharingMeta,
          onPressed: () => const MeasurementSharingRoute().push<void>(context),
        ),
        AppSectionHead(l10n.accountDataDeleteSection, spaced: true),
        AppFlatRow(
          icon: AppIcons.block,
          title: l10n.accountDataDelete,
          detail: l10n.accountDataDeleteMeta,
          destructive: true,
          plainIcon: true,
          onPressed: profile.deletionPending ? null : onDelete,
        ),
      ],
    );
  }
}

/// The loading drawing of the page: its heads and rows, as loaded.
List<AppFlatSkeletonItem> _loadingItems() => <AppFlatSkeletonItem>[
  AppFlatSkeletonItem.head(),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(
    detail: true,
    value: true,
    end: AppFlatSkeletonEnd.none,
  ),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(detail: true),
];
