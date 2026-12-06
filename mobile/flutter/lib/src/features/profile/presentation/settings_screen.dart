import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
/// Log Out. The Settings frames sit on the Surface fill with the tab bar.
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

    final page = AppHeaderPage(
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
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.settingsLoadFailedTitle,
            body: l10n.settingsLoadFailedBody,
            actionLabel: l10n.settingsLoadFailedRetry,
            onAction: () => ref.invalidate(settingsViewModelProvider),
          ),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: AppFlatSkeleton(),
        ),
      },
    );
    // A medium window shows Settings as one centred card on the ground.
    if (inPanes || !context.windowClass.hasRail) return page;
    return _SettingsCard(child: page);
  }
}

/// The medium window's Settings: a 560 card, every corner round, centred on
/// the ground.
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final size = MediaQuery.sizeOf(context);
    return ColoredBox(
      color: colors.bgGround,
      child: Center(
        child: Container(
          width: size.width < 592 ? size.width - 32 : 560,
          height: size.height < 700 ? size.height - 96 : 604,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.bgSurface,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: colors.lineHairline),
          ),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: child,
          ),
        ),
      ),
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
    final shown = inPanes
        ? ref.watch(selectedSettingsPageProvider) ?? SettingsPage.accountData
        : null;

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
        AppSectionHead(l10n.settingsAccountSection),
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

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final designer = ref.watch(designerStatusProvider).value;
    final themeMode = ref.watch(themeModeControllerProvider);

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
        AppSectionHead(l10n.settingsAccountSection),
        AppFlatRow(
          icon: AppIcons.user,
          title: l10n.settingsEditProfileRow,
          detail: l10n.settingsEditProfileRowMeta,
          onPressed: () => const EditProfileRoute().push<void>(context),
        ),
        AppFlatRow(
          icon: AppIcons.lock,
          title: l10n.settingsAccountDataRow,
          detail: l10n.settingsAccountDataRowMeta,
          onPressed: () => const AccountDataRoute().push<void>(context),
        ),
        AppFlatRow(
          icon: AppIcons.bell,
          title: l10n.settingsNotificationsRow,
          detail: l10n.settingsNotificationsRowMeta,
          onPressed: () =>
              const NotificationSettingsRoute().push<void>(context),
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
          onPressed: () => const AppearanceRoute().push<void>(context),
        ),
        AppFlatRow(
          icon: AppIcons.help,
          title: l10n.settingsHelpRow,
          onPressed: () => const HelpSupportRoute().push<void>(context),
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
