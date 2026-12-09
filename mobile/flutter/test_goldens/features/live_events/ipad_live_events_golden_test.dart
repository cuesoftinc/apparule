import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_broadcast_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_summary_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import 'live_golden_frame.dart';

/// Live, Runways and Events on the iPad (C84): each screen across the whole
/// iPad mini window, portrait beside landscape; both themes.
///
/// The route each page is framed as: its rail and ground follow it (the first
/// prefix that matches the golden's name).
const Map<String, String> _paths = <String, String>{
  'runways': '/runways',
  'event_create': '/events/new',
  'events': '/events',
  'event': '/events/evt-bridal-runway',
  'attendees': '/events/evt-bridal-runway/attendees',
  'fashion_weeks': '/fashion-weeks',
  'fashion_week': '/fashion-weeks/fw-afw-nigeria',
  'go_live': '/live/go',
  'broadcast': '/live/go/broadcast',
  'summary': '/live/go/summary',
  'viewer': '/live/live-ifeoma-fittings',
};

void _ipadGolden(
  String name,
  Widget screen, {
  bool designer = false,
  bool loading = false,
}) {
  final path = _paths.entries.firstWhere((e) => name.startsWith(e.key)).value;
  Widget frame(Size size) => liveFrame(
    screen,
    size,
    path: path,
    designer: designer,
    eventRepository: loading ? LoadingEvents() : null,
    liveRepository: loading ? LoadingLive() : null,
  );
  themedGoldenTest(
    '$name iPad',
    fileName: 'ipad_live_$name',
    pumpBeforeTest: loading ? pumpLoading : settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        ...adaptiveScenarios(
          (label, size) => GoldenTestScenario(name: label, child: frame(size)),
        ),
      ],
    ),
  );
}

void main() {
  _ipadGolden('runways', const RunwaysScreen());
  _ipadGolden('events', const EventsHub());
  _ipadGolden('event', const EventsHub(openId: 'evt-bridal-runway'));
  _ipadGolden(
    'attendees',
    const EventAttendeesScreen(id: 'evt-bridal-runway'),
    designer: true,
  );
  _ipadGolden('event_create', const EventCreateScreen(), designer: true);
  _ipadGolden('fashion_weeks', const FashionWeeksHub());
  _ipadGolden('fashion_week', const FashionWeeksHub(openId: 'fw-afw-nigeria'));
  _ipadGolden('go_live', const GoLiveScreen(), designer: true);
  _ipadGolden('go_live_gate', const GoLiveScreen());
  _ipadGolden(
    'broadcast',
    const GoLiveBroadcastScreen(id: 'live-ifeoma-fittings'),
    designer: true,
  );
  _ipadGolden(
    'summary',
    const GoLiveSummaryScreen(id: 'live-ifeoma-fittings'),
    designer: true,
  );
  _ipadGolden('viewer', const LiveViewerScreen(id: 'live-ifeoma-fittings'));
  _ipadGolden(
    'viewer_upcoming',
    const LiveViewerScreen(id: 'live-adaora-runway'),
  );
  _ipadGolden(
    'viewer_ended',
    const LiveViewerScreen(id: 'live-marchetti-replay'),
  );
  _ipadGolden('event_create_gate', const EventCreateScreen());
  _ipadGolden('runways_loading', const RunwaysScreen(), loading: true);
  _ipadGolden('events_loading', const EventsHub(), loading: true);
  _ipadGolden('fashion_weeks_loading', const FashionWeeksHub(), loading: true);
}
