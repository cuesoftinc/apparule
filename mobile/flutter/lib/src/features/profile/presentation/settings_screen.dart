import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 — settings root (Figma `Settings` 562:21420): flat icon rows under the
/// Account, App and Designers section heads. Edit Profile, Account and Data,
/// Notifications, Appearance (theme, language and measurement set), Help and
/// Support, Become a Designer (or the designer and payout status rows) and
/// Log Out. A 13 to 17 account also has Parent Approval (a held one never
/// reaches Settings: the router keeps it on its Parent Approval screen). The
/// Settings frames sit on the Surface fill with the tab bar.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({this.inPanes = false, super.key});

  /// The list pane of an expanded window: a row selects the page beside it
  /// instead of pushing it.
  final bool inPanes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The route's own page keys: the split and the narrowed page below
    // share them, so a page keeps its state across the two.
    if (inPanes) return _page(context, ref);
    return SettingsPageKeyScope(
      child: Consumer(builder: (context, ref, _) => _page(context, ref)),
    );
  }

  Widget _page(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);
    final failed = state.hasError && !state.hasValue;
    final wide = !inPanes && !context.windowClass.isCompact;
    // A failed load is one state across the region, not an error per pane.
    if (wide && !failed && context.windowClass.isExpanded) {
      return const SettingsSplit();
    }
    // Narrowed from the panes with a page open: that page stays, its state
    // kept, with Back to the list.
    final open = wide ? ref.watch(selectedSettingsPageProvider) : null;
    if (open != null) {
      void close() =>
          ref.read(selectedSettingsPageProvider.notifier).select(null);
      return ColoredBox(
        color: context.appColors.bgSurface,
        child: Column(
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: AppHeader(
                title: l10n.settingsTitle,
                backLabel: l10n.settingsBack,
                onBack: close,
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: PaneBack(
                  onBack: close,
                  child: KeyedSubtree(
                    key: SettingsPageKeyScope.keyOf(context, open),
                    child: open.screen,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final page = AppScreen(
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
        _ => AppFlatListSkeleton(items: _loadingItems()),
      },
    );
    // An iPad window: the page's Surface runs edge to edge behind the
    // margins, one ground across the region as its sibling pages.
    return wide
        ? ColoredBox(
            color: context.appColors.bgSurface,
            child: YouInset(child: page),
          )
        : page;
  }
}

/// Whether Settings lists Ads: for an advertiser (an adult designer), and in
/// a store build that may
/// not sell promotion only once the designer has a campaign to look at (the
/// list there leaves drafts out, so a draft alone does not count).
bool _showsAds(WidgetRef ref) {
  if (!(ref.watch(signedInViewerProvider).value?.canAdvertise ?? false)) {
    return false;
  }
  if (ref.capabilityAllows(Capability.buyPromotion)) return true;
  return ref.watch(adsCampaignsProvider).value?.items.isNotEmpty ?? false;
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.profile, required this.inPanes});

  final Profile profile;
  final bool inPanes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final designer =
        ref.watch(signedInViewerProvider).value?.isDesigner ?? false;
    final status = ref.watch(designerStatusProvider).value;
    final themeMode = ref.watch(themeModeControllerProvider);
    final parent = ref.watch(parentConsentStatusProvider).value;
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
        AppSectionHead(l10n.settingsAccountSection),
        if (parent != null)
          AppFlatRow(
            icon: AppIcons.shieldCheck,
            title: l10n.parentConsentRow,
            value: parentConsentLabel(context, parent),
            open: shown == SettingsPage.parentApproval,
            onPressed: () =>
                open(SettingsPage.parentApproval, const ParentApprovalRoute()),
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
        AppSectionHead(l10n.settingsAppSection, spaced: true),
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
          icon: AppIcons.tryOn,
          title: l10n.settingsBodyRow,
          detail: l10n.settingsBodyMeta,
          value: switch (profile.bodyChoice) {
            BodyChoice.women => l10n.bodyChoiceWomen,
            BodyChoice.men => l10n.bodyChoiceMen,
            BodyChoice.neutral => l10n.bodyChoiceNeutral,
          },
          open: shown == SettingsPage.body,
          onPressed: () => open(SettingsPage.body, const BodySettingsRoute()),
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
        AppSectionHead(l10n.settingsCreatorSection, spaced: true),
        if (!designer)
          AppFlatRow(
            icon: AppIcons.sparkles,
            title: l10n.settingsBecomeDesigner,
            detail: l10n.settingsBecomeDesignerMeta,
            onPressed: () =>
                const DesignerOnboardingRoute().push<void>(context),
          )
        else ...<Widget>[
          if (status?.payoutsAvailable ?? true)
            AppFlatRow(
              icon: AppIcons.sparkles,
              title: l10n.settingsDesignerActive,
              // Blank until the status is known: a guess ("pending") would
              // flip to the real line a moment later. The blank keeps the
              // line's height (words undrawn), so the list does not shift.
              detailHidden: status == null,
              detail: status == null
                  ? l10n.settingsPayoutPendingMeta
                  : switch (status.payoutAccount?.kycState) {
                      KycState.verified => l10n.settingsPayoutVerifiedMeta,
                      KycState.lapsed => l10n.settingsPayoutLapsedMeta,
                      _ => l10n.settingsPayoutPendingMeta,
                    },
              onPressed: () => const PayoutAccountRoute().push<void>(context),
            )
          else
            AppFlatRow(
              icon: AppIcons.sparkles,
              title: l10n.settingsDesignerActive,
              detail: l10n.settingsPayoutsUnavailableMeta,
              chevron: false,
            ),
          AppFlatRow(
            icon: AppIcons.sparkles,
            title: l10n.sketchSettingsRow,
            detail: l10n.sketchSettingsMeta,
            onPressed: () => const SketchStudioRoute().push<void>(context),
          ),
          AppFlatRow(
            icon: AppIcons.wallet,
            title: l10n.earningsTitle,
            detail: l10n.settingsEarningsMeta,
            onPressed: () => const EarningsRoute().push<void>(context),
          ),
        ],
        if (designer)
          AppFlatRow(
            icon: AppIcons.bag,
            title: context.l10n.copy060,
            detail: context.l10n.copy067,
            onPressed: () => unawaited(context.push<void>('/designer/shop')),
          ),
        if (designer &&
            ref.capabilityAllows(Capability.live) &&
            (ref.watch(signedInViewerProvider).value?.canHostLive ?? false))
          AppFlatRow(
            icon: AppIcons.radio,
            title: context.l10n.studioGoLive,
            detail: context.l10n.copy068,
            onPressed: () => const GoLiveRoute().push<void>(context),
          ),
        if (_showsAds(ref))
          AppFlatRow(
            icon: AppIcons.megaphone,
            title: context.l10n.copy069,
            detail: ref.capabilityAllows(Capability.buyPromotion)
                ? context.l10n.adsSettingsRowBuy
                : context.l10n.adsSettingsRowStore,
            onPressed: () => const AdsManagerRoute().push<void>(context),
          ),
        if ((ref.watch(signedInViewerProvider).value?.isStaff ?? false) &&
            ref.capabilityOn(Capability.pressBuyers))
          AppFlatRow(
            icon: AppIcons.shieldCheck,
            title: l10n.staffVerificationsTitle,
            detail: l10n.staffVerificationsMeta,
            onPressed: () =>
                unawaited(const StaffVerificationsRoute().push<void>(context)),
          ),
        AppFlatRow(
          icon: AppIcons.users,
          title: l10n.rolesTitle,
          detail: l10n.rolesSettingsRowMeta,
          onPressed: () =>
              unawaited(const RolesSettingsRoute().push<void>(context)),
        ),
        AppFlatRow(
          icon: AppIcons.signOut,
          title: l10n.accountDataLogOut,
          chevron: false,
          onPressed: () => unawaited(_confirmLogOut(context, ref)),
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
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(value: true),
  AppFlatSkeletonItem.row(detail: true, value: true),
  AppFlatSkeletonItem.row(detail: true, end: AppFlatSkeletonEnd.segmented),
  AppFlatSkeletonItem.row(),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.none),
];

/// Log Out asks first, the same on Android and iOS: signing out by a stray
/// tap would drop the shopper onto the sign-in screen.
Future<void> _confirmLogOut(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final sure = await showConfirmSheet(
    context,
    title: l10n.settingsLogOutConfirmTitle,
    body: l10n.settingsLogOutConfirmBody,
    confirmLabel: l10n.accountDataLogOut,
    cancelLabel: l10n.sheetCancel,
    destructive: false,
  );
  if (!sure) return;
  await ref.read(settingsViewModelProvider.notifier).signOut();
}
