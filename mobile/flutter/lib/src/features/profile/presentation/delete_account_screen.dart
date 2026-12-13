import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/profile/presentation/delete_confirm_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Settings · Delete Account (Figma 68:870 iOS, 69:912 Android): the 30-day
/// grace copy, the "What Gets Deleted" label over four flat info rows and the
/// retention note on the Ground, then "Delete My Account" (continues to
/// [DeleteConfirmScreen]) and "Keep My Account". Pops with `true` once
/// deletion is confirmed and with `false` when the account is kept. Export
/// stays one step back, on Account and Data. The account loads first: Loading
/// draws four skeleton rows with "Delete My Account" off (693:24952), Error
/// says "Couldn’t load your account" with Try Again and only "Keep My Account"
/// left (693:25026).
class DeleteAccountScreen extends ConsumerWidget {
  const DeleteAccountScreen({super.key});

  Future<void> _continue(BuildContext context) async {
    final navigator = Navigator.of(context);
    final confirmed = await navigator.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const DeleteConfirmScreen()),
    );
    if (confirmed != null && navigator.mounted) navigator.pop(confirmed);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    Future<bool> open(String url) =>
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final account = ref.watch(settingsViewModelProvider);
    final failed = account.hasError && !account.hasValue;
    final loading = !failed && account.isLoading && !account.hasValue;

    final wide = isYouWide(context);
    final rows = <Widget>[
      AppInfoRow(
        icon: AppIcons.user,
        title: l10n.deleteAccountProfileTitle,
        detail: l10n.deleteAccountProfileDetail,
      ),
      AppInfoRow(
        icon: AppIcons.image,
        title: l10n.deleteAccountPhotosTitle,
        detail: l10n.deleteAccountPhotosDetail,
      ),
      AppInfoRow(
        icon: AppIcons.heart,
        title: l10n.deleteAccountActivityTitle,
        detail: l10n.deleteAccountActivityDetail,
      ),
      AppInfoRow(
        icon: AppIcons.messages,
        title: l10n.deleteAccountMessagesTitle,
        detail: l10n.deleteAccountMessagesDetail,
      ),
    ];
    // The face is 36; the tap area is the 48 touch target.
    final keptLink = ButtonTouchTarget(
      child: Button(
        label: l10n.deleteAccountKeptLink,
        kind: ButtonKind.ghost,
        size: ButtonSize.sm,
        onPressed: () => open(kDeleteAccountKeptUrl),
      ),
    );
    // A label opens a block: the block gap above it, the item gap below.
    const labelGap = EdgeInsets.only(
      top: AppLayoutTokens.blockGap - AppLayoutTokens.itemGap,
    );
    final list = <Widget>[
      Padding(
        padding: labelGap,
        child: Semantics(
          header: true,
          child: Text(
            l10n.deleteAccountListLabel,
            style: typography.label.copyWith(color: colors.textSecondary),
          ),
        ),
      ),
      if (loading)
        for (var i = 0; i < 4; i++) const _SkeletonRow()
      else
        ...rows,
      Padding(
        padding: labelGap,
        child: Semantics(
          header: true,
          child: Text(
            l10n.deleteAccountKeptLabel,
            style: typography.label.copyWith(color: colors.textSecondary),
          ),
        ),
      ),
      Text(
        l10n.deleteAccountRetentionNote,
        style: typography.caption.copyWith(color: colors.textSecondary),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: wide
            // An iPad window: the link at its label's width from the page's
            // start, never across the wide page (C84).
            ? IntrinsicWidth(child: keptLink)
            : keptLink,
      ),
    ];
    final actions = <Widget>[
      if (!failed)
        Button(
          label: l10n.deleteAccountDelete,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: loading ? null : () => _continue(context),
        ),
      Button(
        label: l10n.deleteAccountKeep,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: () => Navigator.of(context).pop(false),
      ),
    ];
    final page = AppScreen(
      heading: l10n.deleteAccountHeading,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(false),
      body: Builder(
        builder: (context) => failed
            ? Center(
                child: StateMessage(
                  kind: StateMessageKind.error,
                  icon: AppIcons.alertCircle,
                  title: l10n.deleteAccountLoadFailedTitle,
                  body: l10n.deleteAccountLoadFailedBody,
                  actionLabel: l10n.settingsLoadFailedRetry,
                  onAction: () => ref.invalidate(settingsViewModelProvider),
                ),
              )
            : SingleChildScrollView(
                padding: appScrollPadding(
                  context,
                  const EdgeInsets.fromLTRB(
                    AppLayoutTokens.pageMargin,
                    AppSpaceTokens.s8,
                    AppLayoutTokens.pageMargin,
                    AppLayoutTokens.itemGap,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayoutTokens.itemGap,
                  children: <Widget>[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AdaptiveMetrics.readableWidth,
                        ),
                        child: Text(
                          l10n.deleteAccountSubtitle,
                          style: typography.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    ...list,
                    // An iPad window: the buttons directly under the list,
                    // Delete My Account first (Figma 1005:15781).
                    if (wide)
                      youInlineActions(actions)
                    else
                      const AppScreenTail(),
                  ],
                ),
              ),
      ),
      actions: wide || failed ? const <Widget>[] : actions,
      actionPlacement: AppActionPlacement.endOfContent,
    );
    // An iPad window (C84): the Figma iPad page (1005:15781), plain, on the
    // region's margins, the list at the readable width in one column.
    return wide ? YouInset(child: page) : page;
  }
}

/// One row of the loading list: a round mark and a bar, as the loaded row.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 54,
    child: Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Skeleton.block(width: 22, height: 22, round: true),
        Skeleton.block(width: 190, height: 12, radius: 6),
      ],
    ),
  );
}
