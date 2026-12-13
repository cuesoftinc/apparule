import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:flutter_test/flutter_test.dart';

// Run under TZ=Africa/Lagos and TZ=America/Los_Angeles as well as the default
// zone; each zone has its own expected strings.
void main() {
  final instant = timeOf('2026-12-12T18:00:00Z');
  final lateInstant = timeOf('2026-12-12T23:30:00Z');
  final offsetHours = instant.timeZoneOffset.inHours;

  const stamps = <int, (String, String, String, String, String)>{
    // offset: (event stamp, clock, date and clock, live time, late stamp)
    0: (
      'Sat 12 Dec · 6 PM',
      '18:00',
      'Dec 12, 18:00',
      '6:00 PM',
      'Sat 12 Dec · 11:30 PM',
    ),
    1: (
      'Sat 12 Dec · 7 PM',
      '19:00',
      'Dec 12, 19:00',
      '7:00 PM',
      'Sun 13 Dec · 12:30 AM',
    ),
    -8: (
      'Sat 12 Dec · 10 AM',
      '10:00',
      'Dec 12, 10:00',
      '10:00 AM',
      'Sat 12 Dec · 3:30 PM',
    ),
  };

  test('an API timestamp is read as the viewer-local instant', () {
    expect(instant.isUtc, isFalse);
    expect(instant.toUtc(), DateTime.utc(2026, 12, 12, 18));
  });

  test('every shared formatter shows the viewer-local time', () {
    final expected = stamps[offsetHours];
    if (expected == null) {
      fail('add the expected strings for UTC offset $offsetHours');
    }
    final utc = instant.toUtc();
    expect(formatEventStamp(utc), expected.$1);
    expect(formatClock(utc), expected.$2);
    expect(formatDateClock(utc), expected.$3);
    expect(liveTime(utc), expected.$4);
    expect(formatEventStamp(lateInstant.toUtc()), expected.$5);
  });
}
