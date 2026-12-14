import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show photoGridDelegate;
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart'
    show LiveLayout;
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_tile.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Models: a search field over a grid of 3:4 tiles, one per model; the
/// signed-in model also sees My Profile. Never lists an account under 18.
class ModelsScreen extends ConsumerStatefulWidget {
  const ModelsScreen({super.key});

  @override
  ConsumerState<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends ConsumerState<ModelsScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final models = ref.watch(modelsListProvider(_query));
    final isModel =
        ref.watch(myRolesProvider).value?.contains(modelRole) ?? false;
    const margin = LiveLayout.partInset;
    final grid = switch (models) {
      AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
        LiveStateView.empty(
          icon: AppIcons.users,
          title: _query.isEmpty
              ? l10n.modelsEmptyTitle
              : l10n.modelsNoMatchTitle,
          body: _query.isEmpty ? l10n.modelsEmptyBody : l10n.modelsNoMatchBody,
        ),
      AsyncValue(:final value?) => _ModelGrid(
        page: value,
        notifier: ref.read(modelsListProvider(_query).notifier),
        margin: margin,
      ),
      AsyncError() => LiveLoadFailed(
        title: l10n.modelsErrorTitle,
        onRetry: () => ref.invalidate(modelsListProvider(_query)),
      ),
      _ => const Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        child: ModelGridSkeleton(count: 8),
      ),
    };
    return LivePage(
      title: l10n.modelsTitle,
      trailing: isModel
          ? AppHeaderAction(
              label: l10n.modelsMyProfile,
              onPressed: () =>
                  unawaited(const ModelEditRoute().push<void>(context)),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s8,
              margin,
              AppSpaceTokens.s12,
            ),
            child: SearchField(
              controller: _search,
              hint: l10n.modelsSearchHint,
              onChanged: _changed,
              onSubmitted: (value) => setState(() => _query = value.trim()),
            ),
          ),
          Expanded(child: grid),
        ],
      ),
    );
  }
}

class _ModelGrid extends StatelessWidget {
  const _ModelGrid({
    required this.page,
    required this.notifier,
    required this.margin,
  });

  final PagedState<ModelSummary> page;
  final PagedNotifier<ModelSummary> notifier;
  final double margin;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, box) => PagedSliversView<ModelSummary>(
        state: page,
        notifier: notifier,
        skeleton: const ModelGridSkeleton(count: 4),
        padding: EdgeInsets.fromLTRB(margin, 0, margin, AppSpaceTokens.s24),
        slivers: <Widget>[
          SliverGrid(
            gridDelegate: photoGridDelegate(
              columns: modelColumns(box.maxWidth - 2 * margin),
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final model = page.items[index];
              return ModelTile(
                title: model.person.displayName,
                meta: model.city,
                imageUrl: model.coverUrl ?? model.person.avatarUrl,
                badge: model.bookable ? null : l10n.modelsNotBooking,
                onPressed: () => unawaited(
                  ModelRoute(
                    username: model.person.username,
                  ).push<void>(context),
                ),
              );
            }, childCount: page.items.length),
          ),
        ],
      ),
    );
  }
}
