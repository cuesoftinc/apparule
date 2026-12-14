import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// One fashion week as a card of the Runways and Fashion Weeks lists: its
/// cover (the first event's when the week has none), name, dates, and how
/// many runways and events it holds once the week has been read.
class FashionWeekListCard extends ConsumerWidget {
  const FashionWeekListCard({required this.week, super.key});

  final FashionWeek week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final detail = ref.watch(fashionWeekDetailProvider(week.id)).value;
    final cover = detail?.cover ?? week.coverAsset;
    return FashionWeekCard(
      name: week.name,
      range: liveDateRange(l10n, week.first, week.last),
      place: week.city,
      cover: livePicture(cover, width: ImageWidth.card),
      eventsLabel: detail == null
          ? null
          : l10n.fashionWeeksCounts(
              detail.runways.length,
              detail.events.length,
            ),
      actionLabel: l10n.fashionWeeksViewShows,
      onPressed: () => openLiveWeek(context, week.id),
      selected: LiveListPane.selectedOf(context) == week.id,
    );
  }
}
