import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 sub-screen — Notifications: the seven per-event toggles, optimistic per
/// MI-18 (the ViewModel flips the snapshot and rolls back on failure).
/// Payment receipts and delivery confirmations are always sent: footer copy,
/// no toggle. No Figma frame draws this screen.
class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppHeaderPage(
      title: l10n.settingsTitle,
      heading: l10n.settingsNotificationsRow,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value?) => _PrefsList(prefs: value.notificationPrefs),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(settingsViewModelProvider),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: AppListSkeleton(rows: 7),
        ),
      },
    );
  }
}

class _PrefsList extends ConsumerWidget {
  const _PrefsList({required this.prefs});

  final NotificationPrefs prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    Future<void> set(NotificationPrefs updated) => ref
        .read(settingsViewModelProvider.notifier)
        .setNotificationPrefs(updated);

    // (label, current value, the prefs snapshot a toggle flips to) — a
    // switch is always a flip, so the target state precomputes.
    final rows = <(String, bool, NotificationPrefs)>[
      (
        l10n.notifPrefQuotesOrderStatus,
        prefs.quotesOrderStatus,
        prefs.copyWith(quotesOrderStatus: !prefs.quotesOrderStatus),
      ),
      (
        l10n.notifPrefNewRequests,
        prefs.newRequests,
        prefs.copyWith(newRequests: !prefs.newRequests),
      ),
      (
        l10n.notifPrefLikesComments,
        prefs.likesComments,
        prefs.copyWith(likesComments: !prefs.likesComments),
      ),
      (
        l10n.notifPrefNewFollowers,
        prefs.newFollowers,
        prefs.copyWith(newFollowers: !prefs.newFollowers),
      ),
      (
        l10n.notifPrefFreshOutfits,
        prefs.freshOutfits,
        prefs.copyWith(freshOutfits: !prefs.freshOutfits),
      ),
      (
        l10n.notifPrefFreshnessReminders,
        prefs.freshnessReminders,
        prefs.copyWith(freshnessReminders: !prefs.freshnessReminders),
      ),
      (
        l10n.notifPrefEmailDigest,
        prefs.emailDigest,
        prefs.copyWith(emailDigest: !prefs.emailDigest),
      ),
    ];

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
        AppListGroup(
          children: <Widget>[
            for (final (label, value, flipped) in rows)
              AppListRow.toggle(
                title: label,
                value: value,
                onChanged: (_) => set(flipped),
              ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        Text(
          l10n.notifPrefAlwaysSent,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}
