import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 — settings root (Figma `Settings` 562:21420): flat icon rows under the
/// Account, App and Designers section heads. Edit Profile, Account and Data,
/// Notifications, Appearance (theme, language and measurement set), Help and
/// Support, Become a Designer (or the designer and payout status rows) and
/// Log Out. A 13 to 17 account also has Parent Approval, with a banner while
/// it waits. The Settings frames sit on the Surface fill with the tab bar.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({this.inPanes = false, super.key});

  /// The list pane of an expanded window: a row selects the page beside it
  /// instead of pushing it.
  final bool inPanes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);
    if (!inPanes && context.windowClass.isExpanded) {
      return const SettingsSplit();
    }

    return AppHeaderPage(
      surface: true,
      heading: l10n.settingsTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const ProfileRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value?) => _SettingsBody(
          profile: value,
          inPanes: inPanes,
        ),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: tabBarClearance(context)),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.settingsLoadFailedTitle,
              body: l10n.settingsLoadFailedBody,
              actionLabel: l10n.settingsLoadFailedRetry,
              onAction: () => ref.invalidate(settingsViewModelProvider),
            ),
          ),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: AppFlatSkeleton(),
        ),
      },
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.profile, required this.inPanes});

  final Profile profile;
  final bool inPanes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final designer = ref.watch(designerStatusProvider).value;
    final themeMode = ref.watch(themeModeControllerProvider);
    final parent = ref.watch(parentConsentStatusProvider).value;
    final shown = inPanes
        ? ref.watch(selectedSettingsPageProvider) ?? SettingsPage.accountData
        : null;

    void openParentConsent() => unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const ParentConsentScreen()),
      ),
    );

    void open(SettingsPage page, GoRouteData route) {
      if (inPanes) {
        ref.read(selectedSettingsPageProvider.notifier).select(page);
      } else {
        unawaited(route.push<void>(context));
      }
    }

    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        if (profile.deletionPending)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
            ),
            child: AppBanner(
              tone: BannerTone.warn,
              message: l10n.settingsDeletionPendingBanner,
            ),
          ),
        if (parent != null && parent.waiting)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
            ),
            child: AppBanner(
              tone: BannerTone.warn,
              message: l10n.parentConsentHeld,
              actionLabel: l10n.parentConsentRow,
              onAction: openParentConsent,
            ),
          ),
        AppSectionHead(l10n.settingsAccountSection),
        if (parent != null)
          AppFlatRow(
            icon: AppIcons.shieldCheck,
            title: l10n.parentConsentRow,
            value: parentConsentLabel(context, parent),
            onPressed: openParentConsent,
          ),
        AppFlatRow(
          icon: AppIcons.user,
          title: l10n.settingsEditProfileRow,
          detail: l10n.settingsEditProfileRowMeta,
          open: shown == SettingsPage.editProfile,
          onPressed: () =>
              open(SettingsPage.editProfile, const EditProfileRoute()),
        ),
        AppFlatRow(
          icon: AppIcons.lock,
          title: l10n.settingsAccountDataRow,
          detail: l10n.settingsAccountDataRowMeta,
          open: shown == SettingsPage.accountData,
          onPressed: () =>
              open(SettingsPage.accountData, const AccountDataRoute()),
        ),
        AppFlatRow(
          icon: AppIcons.bell,
          title: l10n.settingsNotificationsRow,
          detail: l10n.settingsNotificationsRowMeta,
          open: shown == SettingsPage.notifications,
          onPressed: () => open(
            SettingsPage.notifications,
            const NotificationSettingsRoute(),
          ),
        ),
        AppSectionHead(l10n.settingsAppSection),
        AppFlatRow(
          icon: AppIcons.eye,
          title: l10n.settingsAppearanceRow,
          value: switch (themeMode) {
            ThemeMode.system => l10n.settingsThemeSystem,
            ThemeMode.light => l10n.settingsThemeLight,
            ThemeMode.dark => l10n.settingsThemeDark,
          },
          open: shown == SettingsPage.appearance,
          onPressed: () =>
              open(SettingsPage.appearance, const AppearanceRoute()),
        ),
        AppFlatRow.trailing(
          icon: AppIcons.ruler,
          title: l10n.settingsHeightUnitRow,
          detail: l10n.settingsHeightUnitMeta,
          trailing: HeightUnitSwitch(
            unit: ref.watch(heightUnitControllerProvider),
            onChanged: (unit) => unawaited(
              ref.read(heightUnitControllerProvider.notifier).set(unit),
            ),
          ),
        ),
        AppFlatRow(
          icon: AppIcons.help,
          title: l10n.settingsHelpRow,
          open: shown == SettingsPage.help,
          onPressed: () => open(SettingsPage.help, const HelpSupportRoute()),
        ),
        AppSectionHead(l10n.settingsCreatorSection),
        if (designer == null || !designer.enabled)
          AppFlatRow(
            icon: AppIcons.sparkles,
            title: l10n.settingsBecomeDesigner,
            detail: l10n.settingsBecomeDesignerMeta,
            onPressed: () =>
                const DesignerOnboardingRoute().push<void>(context),
          )
        else ...<Widget>[
          AppFlatRow(
            icon: AppIcons.sparkles,
            title: l10n.settingsDesignerActive,
            detail: switch (designer.payoutAccount?.kycState) {
              KycState.verified => l10n.settingsPayoutVerifiedMeta,
              KycState.lapsed => l10n.settingsPayoutLapsedMeta,
              _ => l10n.settingsPayoutPendingMeta,
            },
            onPressed: () => const PayoutAccountRoute().push<void>(context),
          ),
          AppFlatRow(
            icon: AppIcons.wallet,
            title: l10n.earningsTitle,
            detail: l10n.settingsEarningsMeta,
            onPressed: () => const EarningsRoute().push<void>(context),
          ),
        ],
        if (ref.watch(adsViewerProvider).value?.isDesigner ?? false)
          AppFlatRow(
            icon: AppIcons.megaphone,
            title: 'Ads',
            detail: 'Campaigns, budgets and receipts',
            onPressed: () => const AdsManagerRoute().push<void>(context),
          ),
        AppFlatRow(
          icon: AppIcons.arrowBack,
          title: l10n.accountDataLogOut,
          chevron: false,
          onPressed: () =>
              ref.read(settingsViewModelProvider.notifier).signOut(),
        ),
      ],
    );
  }
}
