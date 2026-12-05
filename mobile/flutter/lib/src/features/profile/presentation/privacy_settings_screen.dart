import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// B7 sub-screen — Privacy & consent: the AI-processing consent toggle
/// (camera capture requires it; manual entry stays available), the 30-day
/// photo-retention notice (data-model.md §4), the nearby-recommendations
/// toggle (X-10 explainer copy), the consent history ledger and the
/// canonical privacy-policy link. No Figma frame draws this screen.
class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppHeaderPage(
      title: l10n.settingsTitle,
      heading: l10n.settingsPrivacyRow,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value?) => _PrivacyBody(profile: value),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(settingsViewModelProvider),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: Column(
            children: <Widget>[
              AppListSkeleton(rows: 1),
              AppListSkeleton(rows: 1),
              AppListSkeleton(rows: 2),
            ],
          ),
        ),
      },
    );
  }
}

class _PrivacyBody extends ConsumerWidget {
  const _PrivacyBody({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final prefs = profile.privacyPrefs;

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
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        AppSectionLabel(l10n.privacyAiSection),
        const SizedBox(height: AppSpaceTokens.s10),
        AppListGroup(
          children: <Widget>[
            AppListRow.toggle(
              title: l10n.privacyAiToggle,
              value: prefs.aiProcessing,
              onChanged: (v) => ref
                  .read(settingsViewModelProvider.notifier)
                  .setPrivacyPrefs(prefs.copyWith(aiProcessing: v)),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        helper(l10n.privacyAiHelper),
        const SizedBox(height: AppSpaceTokens.s24),
        AppSectionLabel(l10n.privacyRetentionSection),
        const SizedBox(height: AppSpaceTokens.s8),
        helper(l10n.privacyRetentionBody),
        const SizedBox(height: AppSpaceTokens.s16),
        AppListGroup(
          children: <Widget>[
            AppListRow.toggle(
              title: l10n.privacyNearbyToggle,
              value: prefs.nearbyRecommendations,
              onChanged: (v) => ref
                  .read(settingsViewModelProvider.notifier)
                  .setPrivacyPrefs(prefs.copyWith(nearbyRecommendations: v)),
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        helper(l10n.privacyNearbyHelper),
        const SizedBox(height: AppSpaceTokens.s24),
        AppSectionLabel(l10n.privacyConsentSection),
        const SizedBox(height: AppSpaceTokens.s10),
        AppListGroup(
          children: <Widget>[
            for (final record in profile.consent)
              AppListRow(
                title: l10n.privacyConsentLine(switch (record.document) {
                  'tos' => l10n.privacyConsentTos,
                  'privacy' => l10n.privacyConsentPrivacy,
                  final other => other,
                }, formatMonthDayYear(record.acceptedAt)),
              ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Align(
          alignment: Alignment.centerLeft,
          child: Button(
            label: l10n.privacyReadPolicy,
            kind: ButtonKind.ghost,
            onPressed: () => launchUrl(
              Uri.parse('https://privacy.cuesoft.io'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
      ],
    );
  }
}
