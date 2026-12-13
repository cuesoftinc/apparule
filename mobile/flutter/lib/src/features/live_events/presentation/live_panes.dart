import 'dart:async' show unawaited;

import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The width of the list pane of Events and Fashion Weeks on the expanded
/// iPad frames (111 to 451 of 1133).
const double kLiveListPane = 340;

/// Opens an event: in the detail pane when a list stands beside one, else
/// as a page.
void openLiveEvent(BuildContext context, String id) {
  final select = LiveListPane.maybeOf(context)?.onEvent;
  if (select != null) {
    select(id);
  } else {
    unawaited(EventRoute(id: id).push<void>(context));
  }
}

/// Opens a fashion week: in the detail pane or as a page.
void openLiveWeek(BuildContext context, String id) {
  final select = LiveListPane.maybeOf(context)?.onWeek;
  if (select != null) {
    select(id);
  } else {
    unawaited(FashionWeekRoute(id: id).push<void>(context));
  }
}

/// Whether Events and Fashion Weeks set the list beside the open item: in a
/// landscape window wide enough for two panes (the Figma iPad Events and
/// Fashion Weeks landscape frames). A portrait window shows one page at a
/// time across the region, as its frames do, so a short detail never leaves
/// the lower half of a tall pane empty.
bool _livePanes(BuildContext context) =>
    hasPanes(context) && AdaptiveMetrics.isLandscape(context.windowSize);

/// Events and one event as one page (Figma iPad Events and Event): in a
/// landscape window the list stands beside the open event; a portrait window
/// shows one page at a time, each across the whole region. A list with
/// nothing to open (loading, empty, error) takes the whole region.
class EventsHub extends ConsumerStatefulWidget {
  const EventsHub({this.openId, super.key});

  final String? openId;

  @override
  ConsumerState<EventsHub> createState() => _EventsHubState();
}

class _EventsHubState extends ConsumerState<EventsHub> {
  String? _picked;
  final LiveShownIds _shown = LiveShownIds();
  final GlobalKey _listKey = GlobalKey();

  @override
  void didUpdateWidget(EventsHub old) {
    super.didUpdateWidget(old);
    if (old.openId != widget.openId) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.openId;
    if (!_livePanes(context)) {
      return id == null ? const EventsScreen() : EventScreen(id: id);
    }
    final events = ref.watch(eventsListProvider);
    final list = events.value;
    final open = _shown.open(
      wanted: _picked ?? id,
      all: <String>[...?list?.items.map((e) => e.id)],
    );
    if (open == null && events.isLoading && !events.hasError) {
      // Loading keeps the page's shape: the list pane beside a detail.
      return _ListBeside(
        list: const LiveListPane(
          onEvent: null,
          onWeek: null,
          child: EventsScreen(),
        ),
        detail: const EventLoadingPage(),
        onBack: () {},
      );
    }
    final screen = EventsScreen(key: _listKey);
    return LiveListShown(
      onShown: (ids) => _shown.report(ids, () {
        if (mounted) setState(() {});
      }),
      child: open == null
          ? screen
          : _ListBeside(
              list: LiveListPane(
                onEvent: (picked) => setState(() => _picked = picked),
                onWeek: null,
                selected: open,
                child: screen,
              ),
              detail: EventScreen(key: ValueKey<String>(open), id: open),
              onBack: () => setState(() => _picked = null),
            ),
    );
  }
}

/// Fashion Weeks and one week as one page, as [EventsHub] is for events.
class FashionWeeksHub extends ConsumerStatefulWidget {
  const FashionWeeksHub({this.openId, super.key});

  final String? openId;

  @override
  ConsumerState<FashionWeeksHub> createState() => _FashionWeeksHubState();
}

class _FashionWeeksHubState extends ConsumerState<FashionWeeksHub> {
  String? _picked;
  final LiveShownIds _shown = LiveShownIds();
  final GlobalKey _listKey = GlobalKey();

  @override
  void didUpdateWidget(FashionWeeksHub old) {
    super.didUpdateWidget(old);
    if (old.openId != widget.openId) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.openId;
    if (!_livePanes(context)) {
      return id == null
          ? const FashionWeeksScreen()
          : FashionWeekScreen(id: id);
    }
    final weeks = ref.watch(fashionWeeksListProvider);
    final list = weeks.value;
    final open = _shown.open(
      wanted: _picked ?? id,
      all: <String>[...?list?.items.map((w) => w.id)],
    );
    if (open == null && weeks.isLoading && !weeks.hasError) {
      return _ListBeside(
        list: const LiveListPane(
          onEvent: null,
          onWeek: null,
          child: FashionWeeksScreen(),
        ),
        detail: const FashionWeekLoadingPage(),
        onBack: () {},
      );
    }
    final screen = FashionWeeksScreen(key: _listKey);
    return LiveListShown(
      onShown: (ids) => _shown.report(ids, () {
        if (mounted) setState(() {});
      }),
      child: open == null
          ? screen
          : _ListBeside(
              list: LiveListPane(
                onEvent: null,
                onWeek: (picked) => setState(() => _picked = picked),
                selected: open,
                child: screen,
              ),
              detail: FashionWeekScreen(key: ValueKey<String>(open), id: open),
              onBack: () => setState(() => _picked = null),
            ),
    );
  }
}

/// What a list-and-detail page opens, kept in step with its list's filter:
/// the ids the list shows ([report]), and the item to open among them.
class LiveShownIds {
  List<String>? _ids;

  /// Takes the ids the list shows; [changed] runs after the frame when
  /// they differ from the last ones, so the page rebuilds.
  void report(List<String> ids, VoidCallback changed) {
    if (_same(ids, _ids)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_same(ids, _ids)) return;
      _ids = ids;
      changed();
    });
  }

  static bool _same(List<String> a, List<String>? b) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The item to open: [wanted] while the list shows it (or when it is not
  /// in the list at all, a link to it), else the list's first item; null
  /// when the list shows nothing, so the list takes the whole region.
  String? open({required String? wanted, required List<String> all}) {
    final shown = _ids ?? all;
    if (wanted != null && (shown.contains(wanted) || !all.contains(wanted))) {
      return wanted;
    }
    return shown.isEmpty ? null : shown.first;
  }
}

/// The list pane beside its detail on the app's Ground, the iPad frames'
/// list-detail of Events and Fashion Weeks.
class _ListBeside extends StatelessWidget {
  const _ListBeside({
    required this.list,
    required this.detail,
    required this.onBack,
  });

  final Widget list;
  final Widget detail;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => SplitPanes(
    divider: false,
    ground: context.appColors.bgGround,
    primaryWidth: (width) => kLiveListPane,
    primary: list,
    secondary: PaneBack(onBack: onBack, child: detail),
  );
}
