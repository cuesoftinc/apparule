import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  test('a running multi-day event reads "On now · until", not its start', () {
    final carnival = Event(
      id: 'e1',
      title: 'Edo Carnival',
      host: '',
      hostName: '',
      coverAsset: '',
      startsAt: DateTime(2026, 12, 13, 10),
      endsAt: DateTime(2026, 12, 26, 22),
      venue: 'Ring Road',
      city: 'Benin City',
      going: 0,
    );
    expect(
      eventRowMeta(_en, carnival, now: DateTime(2026, 12, 14, 12)),
      'Ring Road, Benin City · On now · until Sat 26 Dec',
    );
    expect(
      eventRowMeta(_en, carnival, now: DateTime(2026, 12, 12, 12)),
      'Ring Road, Benin City · Sun 13 Dec',
    );
  });

  test('a ticket or invite of a running event reads "On now · until"', () {
    final carnival = EventSummary(
      id: 'e1',
      title: 'Edo Carnival',
      startsAt: DateTime(2026, 12, 13, 10),
      endsAt: DateTime(2026, 12, 26, 22),
      venue: 'Ring Road',
      city: 'Benin City',
    );
    expect(
      eventSummaryMeta(_en, carnival, now: DateTime(2026, 12, 14, 12)),
      'Ring Road, Benin City · On now · until Sat 26 Dec',
    );
  });

  testWidgets('no host name means no "Hosted by" line', (tester) async {
    await pumpComponent(
      tester,
      const EventHeaderInfo(
        title: 'Edo Carnival',
        month: 'DEC',
        day: '13',
        timeLine: 'Sun 13 Dec',
        venueLine: 'Benin City',
      ),
    );
    expect(find.textContaining('Hosted by'), findsNothing);
    expect(find.text('Edo Carnival'), findsOneWidget);
  });
}
