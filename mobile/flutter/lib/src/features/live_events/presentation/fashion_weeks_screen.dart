import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_list_card.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The fashion weeks in pages, shared by the list and its pane.
class FashionWeeksNotifier extends PagedNotifier<FashionWeek> {
  @override
  Future<PagedPage<FashionWeek>> fetchPage(String? cursor) =>
      ref.read(eventRepositoryProvider).fashionWeeksPage(cursor: cursor);

  @override
  Object keyOf(FashionWeek item) => item.id;
}

final AsyncNotifierProvider<FashionWeeksNotifier, PagedState<FashionWeek>>
fashionWeeksListProvider =
    AsyncNotifierProvider.autoDispose<
      FashionWeeksNotifier,
      PagedState<FashionWeek>
    >(FashionWeeksNotifier.new);

/// Fashion Weeks (Figma 419:11231): All, Upcoming and one chip per country,
/// then a card per week and the line saying where the dates come from.
class FashionWeeksScreen extends ConsumerStatefulWidget {
  const FashionWeeksScreen({super.key});

  @override
  ConsumerState<FashionWeeksScreen> createState() => _FashionWeeksScreenState();
}

class _FashionWeeksScreenState extends ConsumerState<FashionWeeksScreen> {
  /// 0 is All, 1 is Upcoming, then one index per country.
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final weeks = ref.watch(fashionWeeksListProvider);
    return LivePage(
      title: l10n.fashionWeeksTitle,
      body: switch (weeks) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          LiveStateView.empty(
            icon: AppIcons.calendar,
            title: l10n.fashionWeeksEmptyTitle,
            body: l10n.fashionWeeksEmptyBody,
            actionLabel: l10n.fashionWeeksEmptyAction,
            onAction: () => unawaited(const EventsRoute().push<void>(context)),
          ),
        AsyncValue(:final value?) => _list(context, value),
        AsyncError() => LiveLoadFailed(
          title: l10n.fashionWeeksErrorTitle,
          onRetry: () => ref.invalidate(fashionWeeksListProvider),
        ),
        _ => const _WeeksSkeleton(),
      },
    );
  }

  Widget _list(BuildContext context, PagedState<FashionWeek> page) {
    final l10n = context.l10n;
    final weeks = page.items;
    final countries = <String>{
      for (final w in weeks)
        if (w.country.isNotEmpty) w.country,
    }.toList()..sort();
    final index = _filter.clamp(0, countries.length + 1);
    final today = ref.watch(clockProvider)();
    final shown = <FashionWeek>[
      for (final w in weeks)
        if (index == 0 ||
            (index == 1 &&
                !w.last.isBefore(
                  DateTime(today.year, today.month, today.day),
                )) ||
            (index > 1 && w.country == countries[index - 2]))
          w,
    ];
    // The detail beside the list follows the filter.
    LiveListShown.report(context, <String>[for (final w in shown) w.id]);
    final notifier = ref.read(fashionWeeksListProvider.notifier);
    return PagedChildrenView<FashionWeek>(skeleton: const SizedBox(),
      state: page,
      notifier: notifier,
      skeleton: const FashionWeeksFooterSkeleton(),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
          child: ChipRow.filter(
            labels: <String>[
              l10n.fashionWeeksFilterAll,
              l10n.fashionWeeksFilterUpcoming,
              ...countries,
            ],
            selected: <int>{index},
            onToggle: (i) => setState(() => _filter = i),
          ),
        ),
        ...weekCards(context, <Widget>[
          for (final week in shown) FashionWeekListCard(week: week),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Text(
            l10n.fashionWeeksNote,
            style: context.appType.caption.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// The week cards of the Fashion Weeks page: a grid of 3:4 cards across an
/// iPad page (as many columns as the width holds), one per line on the
/// phone and in a list pane. The loaded page and its loading layout share
/// it, so the cards arrive where their skeletons stood.
List<Widget> weekCards(BuildContext context, List<Widget> cards) {
  if (LiveLayout.wide(context) && !LiveLayout.inListPane(context)) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
        child: LayoutBuilder(
          builder: (context, box) => LiveGrid(
            columns: LiveLayout.columns(
              box.maxWidth,
              min: LiveLayout.minWeek,
              least: 2,
              most: 3,
            ),
            runGap: AppSpaceTokens.s24,
            children: cards,
          ),
        ),
      ),
    ];
  }
  return <Widget>[
    for (final card in cards)
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
        child: card,
      ),
  ];
}

/// The Fashion Weeks loading layout: the chips, then week card skeletons in
/// [weekCards]' layout, with the open week on the selected plate beside a
/// detail, as the loaded list marks it.
class _WeeksSkeleton extends StatelessWidget {
  const _WeeksSkeleton();

  @override
  Widget build(BuildContext context) {
    final grid = LiveLayout.wide(context) && !LiveLayout.inListPane(context);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(bottom: AppSpaceTokens.s12),
          child: LiveChipsSkeleton(widths: <double>[38, 86, 78]),
        ),
        ...weekCards(context, <Widget>[
          for (var i = 0; i < (grid ? 6 : 2); i++)
            AppSelectedPlate(
              selected: i == 0 && LiveLayout.inListPane(context),
              child: const FashionWeekCardSkeleton(),
            ),
        ]),
      ],
    );
  }
}

/// The next page of fashion week cards while it loads, under the last card in
/// [weekCards]' layout: one card on a phone, one row of the iPad grid.
class FashionWeeksFooterSkeleton extends StatelessWidget {
  const FashionWeeksFooterSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final grid = LiveLayout.wide(context) && !LiveLayout.inListPane(context);
    return Column(
      children: weekCards(context, <Widget>[
        for (var i = 0; i < (grid ? 3 : 1); i++)
          const FashionWeekCardSkeleton(),
      ]),
    );
  }
}
