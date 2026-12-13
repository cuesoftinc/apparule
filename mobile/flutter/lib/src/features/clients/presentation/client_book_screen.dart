import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/client_book_providers.dart';
import 'package:apparule/src/features/clients/presentation/client_form_sheet.dart';
import 'package:apparule/src/features/clients/presentation/client_widgets.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The tailor's client book (R21): every client with when they were last
/// measured, searched by name or contact and sorted four ways. Entered from
/// the Designer Studio.
class ClientBookScreen extends ConsumerStatefulWidget {
  const ClientBookScreen({super.key});

  @override
  ConsumerState<ClientBookScreen> createState() => _ClientBookScreenState();
}

class _ClientBookScreenState extends ConsumerState<ClientBookScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 250),
      () => ref.read(clientQueryProvider.notifier).set(text),
    );
  }

  Future<void> _add() async {
    final input = await showClientFormSheet(
      context,
      title: context.l10n.clientAdd,
      actionLabel: context.l10n.clientAdd,
    );
    if (input == null || !mounted) return;
    final created = await ref.read(clientBookRepositoryProvider).create(input);
    ref.invalidate(clientListProvider);
    if (!mounted) return;
    unawaited(ClientRoute(id: created.client.id).push<void>(context));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewer = ref.watch(signedInViewerProvider).value;
    final designer = viewer?.isDesigner ?? false;
    final list = ref.watch(clientListProvider);
    final query = ref.watch(clientQueryProvider);
    final sort = ref.watch(clientSortProvider);
    final labels = <String>[
      l10n.clientSortName,
      l10n.clientSortMeasured,
      l10n.clientSortOrders,
      l10n.clientSortAdded,
    ];

    Widget body() {
      if (viewer != null && !designer) {
        return EmptyStateBody(
          kind: EmptyStateKind.profileReels,
          title: l10n.clientNotDesignerTitle,
          body: l10n.clientNotDesignerBody,
        );
      }
      final pages = list.value;
      if (list.hasError && pages == null) {
        return Center(
          child: StateMessage.loadFailed(
            context,
            message: l10n.clientLoadError,
            onRetry: () => ref.invalidate(clientListProvider),
          ),
        );
      }
      if (pages == null) {
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          children: List<Widget>.generate(7, (_) => const ClientRowSkeleton()),
        );
      }
      if (pages.items.isEmpty) {
        return query.trim().isNotEmpty
            ? EmptyStateBody(
                kind: EmptyStateKind.discover,
                title: l10n.clientSearchEmptyTitle,
                body: l10n.clientSearchEmptyBody,
                ctaLabel: l10n.clientClearSearch,
                onCta: () {
                  _search.clear();
                  ref.read(clientQueryProvider.notifier).set('');
                },
              )
            : EmptyStateBody(
                kind: EmptyStateKind.profileReels,
                title: l10n.clientEmptyTitle,
                body: l10n.clientEmptyBody,
                ctaLabel: l10n.clientAdd,
                onCta: _add,
              );
      }
      final notifier = ref.read(clientListProvider.notifier);
      return PagedListView<Client>(
        state: pages,
        onRefresh: () => runAction(context, notifier.refresh),
        onLoadMore: () => unawaited(notifier.loadMore()),
        onRetry: () => unawaited(notifier.retry()),
        skeleton: const ClientRowSkeleton(),
        itemBuilder: (context, client, index) => ClientRow(
          client: client,
          onPressed: () =>
              unawaited(ClientRoute(id: client.id).push<void>(context)),
        ),
      );
    }

    final page = AppScreen(
      surface: true,
      heading: l10n.clientBookTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const DesignerStudioRoute().go(context);
        }
      },
      headerAction: designer
          ? Button(
              label: l10n.clientAdd,
              size: ButtonSize.sm,
              icon: AppIcons.plus,
              onPressed: _add,
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (designer || viewer == null) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s8,
                AppSpaceTokens.s16,
                0,
              ),
              child: SearchField(
                controller: _search,
                hint: l10n.clientSearchHint,
                onChanged: _typed,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
              child: ChipRow.filter(
                labels: labels,
                selected: <int>{ClientSort.values.indexOf(sort)},
                onToggle: (i) => ref
                    .read(clientSortProvider.notifier)
                    .set(ClientSort.values[i]),
              ),
            ),
          ],
          Expanded(child: body()),
        ],
      ),
    );
    return context.windowClass.isCompact
        ? page
        : ColoredBox(
            color: context.appColors.bgSurface,
            child: YouInset(child: page),
          );
  }
}
