import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/live_json.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import 'live_stubs.dart';

const String _cover = '/social/looks/adaora-ivory-mermaid.jpg';

/// The payloads the API answers for the seeded personas: every fashion week,
/// event and stream carries a `cover_url`, a replay a `poster_url`.
Map<String, dynamic> _host() => <String, dynamic>{
  'id': 'acc-host',
  'username': 'aisha.garba.atelier',
  'display_name': 'Aisha Garba Atelier',
  'avatar_url': '/social/avatars/maisonadaora.jpg',
  'is_designer': true,
  'verified': true,
};

Map<String, dynamic> _stream(String id, String status, String? cover) =>
    <String, dynamic>{
      'id': id,
      'host': _host(),
      'title': 'Ankara Fittings Live',
      'status': status,
      'cover_url': cover,
      'viewers': 12,
      if (status == 'scheduled') 'scheduled_at': '2999-12-05T18:00:00Z',
      if (status == 'live') 'started_at': '2999-12-05T17:00:00Z',
    };

Map<String, dynamic> _replay(String id, String? poster) => <String, dynamic>{
  'id': id,
  'designer': _host(),
  'caption': 'Aso Oke Weaving Demo',
  'kind': 'replay',
  'view_count': 131,
  'created_at': '2999-12-01T10:00:00Z',
  'playback': <String, dynamic>{'state': 'ready', 'poster_url': poster},
};

Map<String, dynamic> _week(String slug, String? cover) => <String, dynamic>{
  'id': slug,
  'slug': slug,
  'name': 'Week $slug',
  'city': 'Dakar',
  'country': 'Senegal',
  'starts_on': '2999-12-01',
  'ends_on': '2999-12-06',
  'cover_url': cover,
};

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  required String? cover,
  Size size = const Size(393, 1800),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final live = StubLive()
    ..streams = <LiveStream>[
      liveStreamFromJson(_stream('a', 'live', cover)),
      liveStreamFromJson(_stream('b', 'scheduled', cover)),
      replayFromJson(_replay('c', cover)),
    ];
  final events = StubEvents()
    ..weeks = <FashionWeek>[
      fashionWeekFromJson(_week('dakar-fashion-week', cover)),
      fashionWeekFromJson(_week('lagos-fashion-week', cover)),
    ];
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    earningsRepository: EarningsRepositoryFake(
      viewer: ViewerPersona.shopper.username,
      resolveDelay: Duration.zero,
    ),
    liveRepository: live,
    eventRepository: events,
  );
  await tester.pumpAndSettle();
}

int _emptySlots(WidgetTester tester) => find
    .byType(AppPhoto)
    .evaluate()
    .where((e) => (e.widget as AppPhoto).image == null)
    .length;

void main() {
  testWidgets('Runways draws a picture in every tile and week card', (
    tester,
  ) async {
    await _pump(tester, const RunwaysScreen(), cover: _cover);
    expect(find.byType(AppPhoto), findsAtLeast(5));
    expect(_emptySlots(tester), 0);
  });

  testWidgets('Fashion Weeks draws a picture in every card', (tester) async {
    await _pump(tester, const FashionWeeksScreen(), cover: _cover);
    expect(find.byType(AppPhoto), findsAtLeast(2));
    expect(_emptySlots(tester), 0);
  });

  testWidgets('a payload with no cover leaves slots empty, which this test '
      'would catch', (tester) async {
    await _pump(tester, const FashionWeeksScreen(), cover: null);
    expect(_emptySlots(tester), greaterThan(0));
  });
}
