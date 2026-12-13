import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/block_actions.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Blocked Accounts (Settings, Privacy and Consent): everyone the viewer
/// blocked, newest first, each with Unblock; an empty state, the loading
/// rows and an error with Try Again. No Figma frame draws it: it takes the
/// Settings page and the UserRow drawing.
class BlockedAccountsScreen extends ConsumerWidget {
  const BlockedAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(blockedAccountsProvider);
    return AppScreen(
      surface: true,
      heading: l10n.blockedAccountsTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
        if (context.canPop()) {
          context.pop();
        } else {
          const PrivacySettingsRoute().go(context);
        }
      },
      body: Builder(
        builder: (context) => switch (state) {
          AsyncValue(:final value?) when value.items.isEmpty => Center(
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.block,
              title: l10n.blockedAccountsEmptyTitle,
              body: l10n.blockedAccountsEmptyBody,
            ),
          ),
          AsyncValue(:final value?) => PagedListView<BlockedAccount>(skeleton: const SizedBox(),
            state: value,
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            skeleton: const _BlockedRowSkeleton(),
            onRefresh: () => runAction(
              context,
              ref.read(blockedAccountsProvider.notifier).refresh,
            ),
            onLoadMore: () => unawaited(
              ref.read(blockedAccountsProvider.notifier).loadMore(),
            ),
            onRetry: () =>
                unawaited(ref.read(blockedAccountsProvider.notifier).retry()),
            itemBuilder: (context, account, index) =>
                _BlockedRow(key: ValueKey(account.username), account: account),
          ),
          AsyncError() => Center(
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.blockedAccountsErrorTitle,
              body: l10n.reportSheetErrorBody,
              actionLabel: l10n.reportSheetTryAgain,
              onAction: () => ref.invalidate(blockedAccountsProvider),
            ),
          ),
          _ => ListView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: appScrollPadding(
              context,
              const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            ),
            itemBuilder: (context, index) => const _BlockedRowSkeleton(),
          ),
        },
      ),
    );
  }
}

/// The loading drawing of a [_BlockedRow]: the same row with the 48 target
/// of its Unblock button.
class _BlockedRowSkeleton extends StatelessWidget {
  const _BlockedRowSkeleton();

  @override
  Widget build(BuildContext context) => const UserRowSkeleton(
    lineGap: AppSpaceTokens.s2,
    trailing: SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: Center(child: SkeletonButton(size: ButtonSize.sm, width: 84)),
    ),
  );
}

class _BlockedRow extends ConsumerStatefulWidget {
  const _BlockedRow({required this.account, super.key});

  final BlockedAccount account;

  @override
  ConsumerState<_BlockedRow> createState() => _BlockedRowState();
}

class _BlockedRowState extends ConsumerState<_BlockedRow> {
  bool _working = false;

  Future<void> _unblock() async {
    if (_working) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final handle = '@${widget.account.username}';
    setState(() => _working = true);
    try {
      await ref
          .read(blockActionsProvider.notifier)
          .unblock(widget.account.username);
      showAppToastOn(
        messenger,
        l10n.unblockedToast(handle),
        kind: ToastKind.success,
      );
    } on Object {
      if (mounted) setState(() => _working = false);
      showAppToastOn(
        messenger,
        l10n.unblockFailedToast(handle),
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final account = widget.account;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.pageMargin,
        vertical: AppSpaceTokens.s12,
      ),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Avatar(
            name: account.displayName,
            image: seedMediaImageOrNull(account.avatarUrl),
            hairline: true,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s2,
              children: <Widget>[
                Text(
                  account.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                Text(
                  '@${account.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
          // The face is 36; the tap area is the 48 touch target.
          ButtonTouchTarget(
            child: Button(
              label: l10n.unblockAction,
              kind: ButtonKind.secondary,
              size: ButtonSize.sm,
              loading: _working,
              onPressed: _working ? null : () => unawaited(_unblock()),
            ),
          ),
        ],
      ),
    );
  }
}
