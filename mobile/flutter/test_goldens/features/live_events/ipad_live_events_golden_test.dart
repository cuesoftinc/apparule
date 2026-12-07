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

import '../../helpers/golden_themes.dart';
import 'live_golden_frame.dart';

/// Live, Runways and Events on the iPad (C84): each screen across the whole
/// iPad mini window, portrait beside landscape; both themes.
const Size _portrait = Size(744, 1133);
const Size _landscape = Size(1133, 744);

void _ipadGolden(String name, Widget screen, {bool designer = false}) {
  themedGoldenTest(
    '$name iPad',
    fileName: 'ipad_live_$name',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'iPad portrait',
          child: liveFrame(screen, _portrait, designer: designer),
        ),
        GoldenTestScenario(
          name: 'iPad landscape',
          child: liveFrame(screen, _landscape, designer: designer),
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
}
