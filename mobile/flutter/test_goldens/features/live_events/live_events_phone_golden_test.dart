import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_broadcast_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_summary_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import 'live_golden_frame.dart';

/// Live, Runways and Events on the phone: every screen of the family held
/// to its phone layout. These were drawn from the screens before the iPad
/// layouts (C84) were added and stay byte for byte; both themes.
const Size _phone = Size(393, 852);

void _golden(
  String name,
  Widget screen, {
  bool designer = false,
  bool loading = false,
}) {
  themedGoldenTest(
    '$name phone',
    fileName: 'live_${name}_phone',
    pumpBeforeTest: loading ? pumpLoading : settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'phone',
          child: liveFrame(
            screen,
            _phone,
            designer: designer,
            eventRepository: loading ? LoadingEvents() : null,
            liveRepository: loading ? LoadingLive() : null,
          ),
        ),
      ],
    ),
  );
}

/// The screens of the family, each with the persona that reaches it.
final List<(String, Widget, bool)> _screens = <(String, Widget, bool)>[
  ('runways', const RunwaysScreen(), false),
  ('events', const EventsScreen(), false),
  ('event', const EventScreen(id: 'evt-bridal-runway'), false),
  ('event_host', const EventScreen(id: 'evt-bridal-runway'), true),
  (
    'attendees',
    const EventAttendeesScreen(id: 'evt-bridal-runway'),
    true,
  ),
  ('event_create', const EventCreateScreen(), true),
  ('event_create_gate', const EventCreateScreen(), false),
  ('fashion_weeks', const FashionWeeksScreen(), false),
  ('fashion_week', const FashionWeekScreen(id: 'fw-afw-nigeria'), false),
  ('go_live', const GoLiveScreen(), true),
  ('go_live_gate', const GoLiveScreen(), false),
  (
    'broadcast',
    const GoLiveBroadcastScreen(id: 'live-ifeoma-fittings'),
    true,
  ),
  (
    'summary',
    const GoLiveSummaryScreen(id: 'live-ifeoma-fittings'),
    true,
  ),
  ('viewer', const LiveViewerScreen(id: 'live-ifeoma-fittings'), false),
  ('viewer_upcoming', const LiveViewerScreen(id: 'live-adaora-runway'), false),
  ('viewer_ended', const LiveViewerScreen(id: 'live-marchetti-replay'), false),
];

/// The Loading layouts, drawn while the lists never land.
final List<(String, Widget)> _loading = <(String, Widget)>[
  ('runways_loading', const RunwaysScreen()),
  ('events_loading', const EventsScreen()),
  ('fashion_weeks_loading', const FashionWeeksScreen()),
];

void main() {
  for (final (name, screen, designer) in _screens) {
    _golden(name, screen, designer: designer);
  }
  for (final (name, screen) in _loading) {
    _golden(name, screen, loading: true);
  }
}
