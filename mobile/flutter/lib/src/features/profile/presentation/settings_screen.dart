import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// B7 — settings root (C9's gear): the identity block, the creator-profile
/// section (Become a designer, or the designer and payout status rows), the
/// tri-state Appearance control persisting via PersistenceService, the
/// measurement set, the three sub-screen rows (Notifications, Privacy &
/// consent, Account & data), language and the canonical legal links. Sign-out
/// lives on Account & data. No Figma frame draws this screen: it is built
/// from the Settings frames' recipe (large-title header, surface groups).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppHeaderPage(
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
        AsyncData(:final value?) => _SettingsBody(profile: value),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(settingsViewModelProvider),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: Column(
            children: <Widget>[AppListSkeleton(), AppListSkeleton(rows: 2)],
          ),
        ),
      },
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final designer = ref.watch(designerStatusProvider).value;
    final themeMode = ref.watch(themeModeControllerProvider);

    Widget section(String label, Widget group) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s10,
      children: <Widget>[AppSectionLabel(label), group],
    );

    final identity = switch (profile.signInMethod) {
      SignInMethod.google => l10n.settingsIdentityGoogle(profile.email),
      SignInMethod.apple => l10n.settingsIdentityApple(profile.email),
      SignInMethod.emailCode => l10n.settingsIdentityEmailCode(profile.email),
      null => profile.email,
    };

    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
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
        section(
          l10n.settingsAccountSection,
          AppListGroup(
            children: <Widget>[
              AppListRow(
                title: profile.displayName,
                detail: '@${profile.username} · $identity',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s24),
        section(
          l10n.settingsCreatorSection,
          AppListGroup(
            children: <Widget>[
              if (designer == null || !designer.enabled)
                AppListRow(
                  title: l10n.settingsBecomeDesigner,
                  detail: l10n.settingsBecomeDesignerMeta,
                  onPressed: () =>
                      const DesignerOnboardingRoute().push<void>(context),
                )
              else ...<Widget>[
                AppListRow(
                  title: l10n.settingsDesignerActive,
                  detail: switch (designer.payoutAccount?.kycState) {
                    KycState.verified => l10n.settingsPayoutVerifiedMeta,
                    KycState.lapsed => l10n.settingsPayoutLapsedMeta,
                    _ => l10n.settingsPayoutPendingMeta,
                  },
                  onPressed: () =>
                      const PayoutAccountRoute().push<void>(context),
                ),
                AppListRow(
                  title: l10n.earningsTitle,
                  detail: l10n.settingsEarningsMeta,
                  onPressed: () => const EarningsRoute().push<void>(context),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s24),
        section(
          l10n.settingsAppearanceSection,
          AppListGroup(
            children: <Widget>[
              AppListRow(
                title: l10n.settingsTheme,
                bottom: _Fit(
                  AppSegmentedControl<ThemeMode>(
                    segments: <(ThemeMode, String)>[
                      (ThemeMode.system, l10n.settingsThemeSystem),
                      (ThemeMode.light, l10n.settingsThemeLight),
                      (ThemeMode.dark, l10n.settingsThemeDark),
                    ],
                    selected: themeMode,
                    onChanged: (mode) => ref
                        .read(themeModeControllerProvider.notifier)
                        .set(mode),
                  ),
                ),
              ),
              AppListRow(
                title: l10n.settingsLanguage,
                trailing: Text(
                  l10n.settingsLanguageEnglish,
                  style: typography.body.copyWith(color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s24),
        section(
          l10n.settingsMeasurementSet,
          AppListGroup(
            children: <Widget>[
              // A null template reads as the default set (Women) until the
              // one-time chooser or a tap here sets it.
              AppListRow(
                title: l10n.settingsMeasurementSetMeta,
                bottom: _Fit(
                  AppSegmentedControl<MeasurementTemplate>(
                    segments: <(MeasurementTemplate, String)>[
                      (
                        MeasurementTemplate.women,
                        l10n.manualTemplateWomenShort,
                      ),
                      (MeasurementTemplate.men, l10n.manualTemplateMenShort),
                    ],
                    selected:
                        profile.measurementTemplate ??
                        MeasurementTemplate.women,
                    onChanged: (template) => unawaited(
                      ref
                          .read(settingsViewModelProvider.notifier)
                          .setMeasurementTemplate(template),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s24),
        AppListGroup(
          children: <Widget>[
            AppListRow(
              title: l10n.settingsNotificationsRow,
              detail: l10n.settingsNotificationsRowMeta,
              onPressed: () =>
                  const NotificationSettingsRoute().push<void>(context),
            ),
            AppListRow(
              title: l10n.settingsPrivacyRow,
              detail: l10n.settingsPrivacyRowMeta,
              onPressed: () => const PrivacySettingsRoute().push<void>(context),
            ),
            AppListRow(
              title: l10n.settingsAccountDataRow,
              detail: l10n.settingsAccountDataRowMeta,
              onPressed: () => const AccountDataRoute().push<void>(context),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s20),
        // Legal footer — the canonical Cuesoft policies, the same pair as
        // the C1 footer.
        Wrap(
          children: <Widget>[
            _LegalLink(
              label: l10n.signInLegalTerms,
              uri: Uri.parse('https://terms.cuesoft.io'),
            ),
            _LegalLink(
              label: l10n.signInLegalPrivacy,
              uri: Uri.parse('https://privacy.cuesoft.io'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shrinks a segmented control that outgrows its row (large text sizes)
/// instead of overflowing.
class _Fit extends StatelessWidget {
  const _Fit(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );
}

class _LegalLink extends StatelessWidget {
  const _LegalLink({required this.label, required this.uri});

  final String label;
  final Uri uri;

  @override
  Widget build(BuildContext context) {
    return Button(
      label: label,
      kind: ButtonKind.ghost,
      size: ButtonSize.sm,
      onPressed: () => launchUrl(uri, mode: LaunchMode.externalApplication),
    );
  }
}
