import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/client_book_providers.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Measurement Sharing (R5): the designers that asked to see the caller's
/// measurements, the ones that can, and a way to share with a designer first.
/// Each share is the caller's consent and ends the moment they stop it.
class MeasurementSharingScreen extends ConsumerStatefulWidget {
  const MeasurementSharingScreen({super.key});

  @override
  ConsumerState<MeasurementSharingScreen> createState() =>
      _MeasurementSharingScreenState();
}

class _MeasurementSharingScreenState
    extends ConsumerState<MeasurementSharingScreen> {
  final TextEditingController _designer = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _designer.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.clientActionFailed;
    try {
      await work();
      ref.invalidate(measurementSharesProvider);
    } on Object {
      showAppToastOn(messenger, failed, kind: ToastKind.error);
    }
  }

  Future<void> _shareFirst() async {
    final l10n = context.l10n;
    final name = _designer.text.trim().replaceFirst('@', '');
    if (name.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(clientBookRepositoryProvider).shareWith(name);
      ref.invalidate(measurementSharesProvider);
      _designer.clear();
    } on Object catch (error) {
      _error = isNoAccess(error)
          ? l10n.sharingMinor
          : apiErrorCode(error) == 'validation_failed'
          ? l10n.sharingNoDesigner
          : l10n.clientActionFailed;
    }
    if (mounted) setState(() => _busy = false);
  }

  String _line(MeasurementShare share) {
    final l10n = context.l10n;
    return switch (share.status) {
      ShareStatus.pending => l10n.sharingLineAsked,
      ShareStatus.active => l10n.sharingLineActive,
      ShareStatus.revoked => l10n.sharingLineStopped,
      ShareStatus.declined => l10n.sharingLineDeclined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final shares = ref.watch(measurementSharesProvider);
    final repo = ref.read(clientBookRepositoryProvider);

    Widget body() {
      final pages = shares.value;
      final items = pages?.items;
      if (shares.hasError && pages == null) {
        return Center(
          child: StateMessage.loadFailed(
            context,
            message: l10n.sharingLoadError,
            onRetry: () => ref.invalidate(measurementSharesProvider),
          ),
        );
      }
      if (pages == null || items == null) {
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s8,
                AppSpaceTokens.s16,
                0,
              ),
              child: SkeletonText(style: type.body, lines: 3),
            ),
            const AppSectionHeadSkeleton(),
            const AppFlatRowSkeleton(
              trailing: Skeleton.block(width: 56, height: 40, radius: 20),
            ),
            const AppSectionHeadSkeleton(),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  Expanded(
                    child: Skeleton.block(
                      width: double.infinity,
                      height: kFieldMinHeight,
                      radius: context.appRadii.md,
                    ),
                  ),
                  Skeleton.block(
                    width: 88,
                    height: kFieldMinHeight,
                    radius: context.appRadii.md,
                  ),
                ],
              ),
            ),
          ],
        );
      }
      final requests = <MeasurementShare>[
        for (final s in items)
          if (s.status == ShareStatus.pending && s.requestedByDesigner) s,
      ];
      final active = <MeasurementShare>[
        for (final s in items)
          if (s.status == ShareStatus.active) s,
      ];
      final ended = <MeasurementShare>[
        for (final s in items)
          if (s.status == ShareStatus.revoked ||
              s.status == ShareStatus.declined)
            s,
      ];
      final notifier = ref.read(measurementSharesProvider.notifier);
      return AppRefreshScrollView(
        onRefresh: () => runAction(context, notifier.refresh),
        onNearEnd:
            pages.hasMore && !pages.loadingMore && pages.loadMoreError == null
            ? () => unawaited(notifier.loadMore())
            : null,
        slivers: <Widget>[
          SliverList(
            delegate: SliverChildListDelegate(<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s8,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Text(
                  l10n.sharingBody,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
              ),
              if (requests.isNotEmpty)
                AppSectionHead(l10n.sharingRequestsSection),
              for (final share in requests)
                AppFlatRow.trailing(
                  icon: AppIcons.ruler,
                  title: share.title,
                  detail: _line(share),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      Button(
                        label: l10n.sharingDecline,
                        kind: ButtonKind.ghost,
                        size: ButtonSize.sm,
                        onPressed: () =>
                            unawaited(_run(() => repo.revokeShare(share.id))),
                      ),
                      Button(
                        label: l10n.sharingShare,
                        size: ButtonSize.sm,
                        onPressed: () =>
                            unawaited(_run(() => repo.acceptShare(share.id))),
                      ),
                    ],
                  ),
                ),
              AppSectionHead(l10n.sharingWithSection),
              if (active.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s16,
                    vertical: AppSpaceTokens.s8,
                  ),
                  child: Text(
                    l10n.sharingNone,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                ),
              for (final share in active)
                AppFlatRow.trailing(
                  icon: AppIcons.ruler,
                  title: share.title,
                  detail: _line(share),
                  trailing: Button(
                    label: l10n.sharingStop,
                    kind: ButtonKind.ghost,
                    size: ButtonSize.sm,
                    onPressed: () =>
                        unawaited(_run(() => repo.revokeShare(share.id))),
                  ),
                ),
              AppSectionHead(l10n.sharingShareSection),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    Expanded(
                      child: AppTextField(
                        controller: _designer,
                        hintText: l10n.sharingDesignerHint,
                        errorText: _error,
                        textInputAction: TextInputAction.send,
                        onChanged: (_) => setState(() => _error = null),
                        onSubmitted: (_) => unawaited(_shareFirst()),
                      ),
                    ),
                    Button(
                      label: l10n.sharingShare,
                      matchField: true,
                      loading: _busy,
                      onPressed: _designer.text.trim().isEmpty
                          ? null
                          : () => unawaited(_shareFirst()),
                    ),
                  ],
                ),
              ),
              if (ended.isNotEmpty) AppSectionHead(l10n.sharingStoppedSection),
              for (final share in ended)
                AppFlatRow(
                  icon: AppIcons.ruler,
                  title: share.title,
                  detail: _line(share),
                  chevron: false,
                ),
            ]),
          ),
          PagedFooter<MeasurementShare>(
            state: pages,
            onRetry: () => unawaited(notifier.retry()),
            skeleton: const AppFlatRowSkeleton(),
          ),
        ],
      );
    }

    final page = AppScreen(
      surface: true,
      heading: l10n.sharingTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) context.pop();
      },
      body: body(),
    );
    return context.windowClass.isCompact
        ? page
        : ColoredBox(
            color: context.appColors.bgSurface,
            child: YouInset(child: page),
          );
  }
}
