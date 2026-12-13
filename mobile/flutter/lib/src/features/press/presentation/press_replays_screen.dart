import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Replays held for verified press before they open to everyone.
class PressReplaysScreen extends ConsumerWidget {
  const PressReplaysScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final replays = ref.watch(pressReplaysProvider);
    return LivePage(
      title: l10n.pressReplaysTitle,
      body: switch (replays) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          LiveStateView.empty(
            icon: AppIcons.play,
            title: l10n.pressReplaysEmpty,
          ),
        AsyncValue(:final value?) => PagedChildrenView<PressReplay>(
          state: value,
          notifier: ref.read(pressReplaysProvider.notifier),
          skeleton: const SkeletonFlatRow(chevron: false),
          padding: EdgeInsets.zero,
          screenInsets: false,
          systemPadding: true,
          children: <Widget>[
            for (final replay in value.items)
              AppFlatRow(
                icon: AppIcons.play,
                title: replay.caption,
                detail: replay.designerName,
                chevron: false,
              ),
          ],
        ),
        AsyncError(:final error) when isNoAccess(error) =>
          LiveStateView.noAccess(title: l10n.pressReplaysLocked),
        AsyncError() => LiveLoadFailed(
          title: l10n.pressLoadFailedTitle,
          onRetry: () => ref.invalidate(pressReplaysProvider),
        ),
        _ => const SkeletonFlatRows(rows: 8, chevron: false),
      },
    );
  }
}
