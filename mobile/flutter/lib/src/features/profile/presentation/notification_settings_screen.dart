import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 sub-screen — Notifications (Figma 562:21503): the seven per-event
/// toggles as flat icon rows under Activity, Updates and Email section
/// heads, optimistic per MI-18 (the ViewModel flips the snapshot and rolls
/// back on failure). Payment receipts and delivery confirmations are always
/// sent: footer copy, no toggle. The Figma rows with no preference behind
/// them (Messages, Live Started, Event Reminders, Ads and Offers) are not
/// drawn: a switch that saves nothing is worse than none.
class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppScreen(
      surface: true,
      heading: l10n.settingsNotificationsRow,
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
        AsyncData(:final value?) => _PrefsList(prefs: value.notificationPrefs),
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

    Widget row(
      IconData icon,
      String label, {
      required bool on,
      required NotificationPrefs flipped,
    }) => AppFlatRow.toggle(
      icon: icon,
      title: label,
      value: on,
      onChanged: (_) => set(flipped),
    );

    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        AppSectionHead(l10n.notifSectionActivity),
        row(
          AppIcons.heart,
          l10n.notifPrefLikesComments,
          on: prefs.likesComments,
          flipped: prefs.copyWith(likesComments: !prefs.likesComments),
        ),
        row(
          AppIcons.users,
          l10n.notifPrefNewFollowers,
          on: prefs.newFollowers,
          flipped: prefs.copyWith(newFollowers: !prefs.newFollowers),
        ),
        row(
          AppIcons.bag,
          l10n.notifPrefQuotesOrderStatus,
          on: prefs.quotesOrderStatus,
          flipped: prefs.copyWith(quotesOrderStatus: !prefs.quotesOrderStatus),
        ),
        row(
          AppIcons.messages,
          l10n.notifPrefNewRequests,
          on: prefs.newRequests,
          flipped: prefs.copyWith(newRequests: !prefs.newRequests),
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        AppSectionHead(l10n.notifSectionUpdates),
        row(
          AppIcons.sparkles,
          l10n.notifPrefFreshOutfits,
          on: prefs.freshOutfits,
          flipped: prefs.copyWith(freshOutfits: !prefs.freshOutfits),
        ),
        row(
          AppIcons.ruler,
          l10n.notifPrefFreshnessReminders,
          on: prefs.freshnessReminders,
          flipped: prefs.copyWith(
            freshnessReminders: !prefs.freshnessReminders,
          ),
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        AppSectionHead(l10n.notifSectionEmail),
        row(
          AppIcons.mail,
          l10n.notifPrefEmailDigest,
          on: prefs.emailDigest,
          flipped: prefs.copyWith(emailDigest: !prefs.emailDigest),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppLayoutTokens.pageMargin,
            AppLayoutTokens.itemGap,
            AppLayoutTokens.pageMargin,
            AppLayoutTokens.sectionGap,
          ),
          child: Text(
            l10n.notifPrefAlwaysSent,
            style: typography.caption.copyWith(color: colors.textSecondary),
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
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.gap(AppLayoutTokens.blockGap),
  AppFlatSkeletonItem.head(),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.gap(AppLayoutTokens.blockGap),
  AppFlatSkeletonItem.head(),
  AppFlatSkeletonItem.row(end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.note(
    top: AppLayoutTokens.itemGap,
    bottom: AppLayoutTokens.sectionGap,
  ),
];
