import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// B7 sub-screen — Privacy & consent: the model-training opt-in (off and
/// unticked until granted, each grant or withdrawal a new consent record with
/// the latest winning; never available to a 13 to 17 account, so shown
/// disabled with its reason), the 30-day photo-retention notice
/// (data-model.md §4), the nearby-recommendations toggle (X-10 explainer
/// copy), the consent history ledger and the canonical privacy-policy link,
/// as flat rows under section heads. No Figma frame draws this screen: it
/// takes the Settings row style.
class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppScreen(
      surface: true,
      heading: l10n.settingsPrivacyRow,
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
        AsyncData(:final value?) => _PrivacyBody(profile: value),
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
    final teen = profile.isTeen;
    // Each grant or withdrawal is a new record and the latest one wins: the
    // history shows one model-training line, the newest.
    final records = <ConsentRecord>[
      for (final record in profile.consent)
        if (record.document != 'model_training') record,
    ];
    final training = profile.consent
        .where((record) => record.document == 'model_training')
        .fold<ConsentRecord?>(
          null,
          (latest, record) =>
              latest == null || record.acceptedAt.isAfter(latest.acceptedAt)
              ? record
              : latest,
        );

    Widget helper(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s4,
        AppLayoutTokens.pageMargin,
        AppLayoutTokens.itemGap,
      ),
      child: Text(
        text,
        style: typography.caption.copyWith(color: colors.textSecondary),
      ),
    );

    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        AppSectionHead(l10n.privacyTrainingSection),
        AppFlatRow.toggle(
          icon: AppIcons.sparkles,
          title: l10n.privacyTrainingToggle,
          value: !teen && prefs.modelTraining,
          onChanged: teen
              ? null
              : (v) => ref
                    .read(settingsViewModelProvider.notifier)
                    .setPrivacyPrefs(prefs.copyWith(modelTraining: v)),
        ),
        helper(
          teen ? l10n.privacyTrainingTeen : l10n.privacyTrainingHelper,
        ),
        AppSectionHead(l10n.privacyRetentionSection, spaced: true),
        helper(l10n.privacyRetentionBody),
        AppSectionHead(l10n.privacyNearbySection, spaced: true),
        AppFlatRow.toggle(
          icon: AppIcons.mapPin,
          title: l10n.privacyNearbyToggle,
          value: prefs.nearbyRecommendations,
          onChanged: (v) => ref
              .read(settingsViewModelProvider.notifier)
              .setPrivacyPrefs(prefs.copyWith(nearbyRecommendations: v)),
        ),
        helper(l10n.privacyNearbyHelper),
        AppSectionHead(l10n.privacySharingSection, spaced: true),
        AppFlatRow.toggle(
          icon: AppIcons.link,
          title: l10n.privacyShareLinksToggle,
          value: prefs.shareLinks,
          onChanged: (v) => ref
              .read(settingsViewModelProvider.notifier)
              .setPrivacyPrefs(prefs.copyWith(shareLinks: v)),
        ),
        helper(l10n.privacyShareLinksHelper),
        AppSectionHead(l10n.privacyEventsSection, spaced: true),
        AppFlatRow.toggle(
          icon: AppIcons.users,
          title: l10n.privacyGuestListsToggle,
          value: prefs.appearOnGuestLists,
          onChanged: (v) => ref
              .read(settingsViewModelProvider.notifier)
              .setPrivacyPrefs(prefs.copyWith(appearOnGuestLists: v)),
        ),
        helper(l10n.privacyGuestListsHelper),
        AppSectionHead(l10n.privacySafetySection, spaced: true),
        AppFlatRow(
          icon: AppIcons.block,
          title: l10n.blockedAccountsTitle,
          detail: l10n.blockedAccountsRowMeta,
          onPressed: () => openSettingsPage(
            context,
            ref,
            SettingsPage.blockedAccounts,
            const BlockedAccountsRoute(),
          ),
        ),
        AppSectionHead(l10n.privacyConsentSection, spaced: true),
        for (final record in <ConsentRecord>[...records, ?training])
          AppFlatRow(
            icon: AppIcons.circleCheck,
            title: record.document == 'model_training'
                ? (prefs.modelTraining
                      ? l10n.privacyConsentTrainingGranted(
                          formatMonthDayYear(record.acceptedAt),
                        )
                      : l10n.privacyConsentTrainingWithdrawn(
                          formatMonthDayYear(record.acceptedAt),
                        ))
                : l10n.privacyConsentLine(switch (record.document) {
                    'tos' => l10n.privacyConsentTos,
                    'privacy' => l10n.privacyConsentPrivacy,
                    final other => other,
                  }, formatMonthDayYear(record.acceptedAt)),
            chevron: false,
          ),
        AppFlatRow(
          icon: AppIcons.link,
          title: l10n.helpPrivacyRow,
          onPressed: () => launchUrl(
            Uri.parse(kPrivacyUrl),
            mode: LaunchMode.externalApplication,
          ),
        ),
      ],
    );
  }
}

/// The loading drawing of the page: its heads and rows, as loaded.
List<AppFlatSkeletonItem> _loadingItems() => <AppFlatSkeletonItem>[
  AppFlatSkeletonItem.head(),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.note(),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.note(lines: 3),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.note(),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.note(),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.head(spaced: true),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.none),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.none),
  AppFlatSkeletonItem.row(),
];
