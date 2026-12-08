import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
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

/// The fashion weeks, read once for the list and its pane.
final FutureProvider<List<FashionWeek>> fashionWeeksListProvider =
    FutureProvider.autoDispose<List<FashionWeek>>(
      (ref) => ref.watch(eventRepositoryProvider).fashionWeeks(),
    );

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
        AsyncValue(:final value?) when value.isEmpty => LiveStateView.empty(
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

  Widget _list(BuildContext context, List<FashionWeek> weeks) {
    final l10n = context.l10n;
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
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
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
        if (LiveLayout.wide(context) && !LiveLayout.inListPane(context))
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
                children: <Widget>[
                  for (final week in shown) FashionWeekListCard(week: week),
                ],
              ),
            ),
          )
        else
          for (final week in shown)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                0,
                AppSpaceTokens.s16,
                AppSpaceTokens.s24,
              ),
              child: FashionWeekListCard(week: week),
            ),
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

class _WeeksSkeleton extends StatelessWidget {
  const _WeeksSkeleton();

  @override
  Widget build(BuildContext context) =>
      LiveLayout.wide(context) ? const _WideWeeksSkeleton() : _phone();

  Widget _phone() => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      const Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          LiveBar(width: 44, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      for (var i = 0; i < 2; i++) ...<Widget>[
        LayoutBuilder(
          builder: (context, box) =>
              LiveBar(width: box.maxWidth, height: 140, radius: 16),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        const LiveBar(width: 220, height: 20),
        const SizedBox(height: AppSpaceTokens.s8),
        const LiveBar(width: 160, height: 14),
        const SizedBox(height: AppSpaceTokens.s24),
      ],
    ],
  );
}

/// The iPad loading layout, drawn as the loaded list is: the chips, then
/// the week cards with their iPad cover shape, one per line in a list pane
/// and in the loaded grid's columns across a page.
class _WideWeeksSkeleton extends StatelessWidget {
  const _WideWeeksSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      const Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          LiveBar(width: 44, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      LayoutBuilder(
        builder: (context, box) {
          final columns = LiveLayout.inListPane(context)
              ? 1
              : LiveLayout.columns(
                  box.maxWidth,
                  min: LiveLayout.minWeek,
                  least: 2,
                  most: 3,
                );
          final w = LiveLayout.cell(box.maxWidth, columns);
          return LiveGrid(
            columns: columns,
            runGap: AppSpaceTokens.s24,
            children: <Widget>[
              for (var i = 0; i < 2 * columns; i++)
                // Beside a detail the first week is the open one: its card
                // stands on the selected plate, as it will once loaded.
                AppSelectedPlate(
                  selected: i == 0 && LiveLayout.inListPane(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      LiveBar(
                        width: w,
                        height: w / FashionWeekCard.wideCoverAspect,
                        radius: 16,
                      ),
                      const LiveBar(width: 220, height: 20),
                      const LiveBar(width: 160, height: 14),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
