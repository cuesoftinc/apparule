import 'package:apparule/src/core/sample/sample_clock.dart';

/// A live stream. A stream's peak is at least its live count.
class SampleLiveStream {
  const SampleLiveStream({
    required this.id,
    required this.host,
    required this.title,
    required this.state,
    required this.still,
    required this.watching,
    required this.peak,
    this.startsInMinutes,
    this.lookPostId,
    this.eventId,
  });

  final String id;
  final String host;
  final String title;

  /// `live`, `upcoming` or `replay`.
  final String state;
  final String still;
  final int watching;
  final int peak;
  final int? startsInMinutes;
  final String? lookPostId;
  final String? eventId;

  DateTime? get startsAt => startsInMinutes == null
      ? null
      : sampleIn(Duration(minutes: startsInMinutes!));
}

/// A social event. The date sits inside its fashion week's range.
class SampleEvent {
  const SampleEvent({
    required this.id,
    required this.title,
    required this.host,
    required this.still,
    required this.startsIn,
    required this.venue,
    required this.city,
    required this.going,
    this.fashionWeekId,
  });

  final String id;
  final String title;
  final String host;
  final String still;
  final Duration startsIn;
  final String venue;
  final String city;
  final int going;
  final String? fashionWeekId;

  DateTime get startsAt => sampleIn(startsIn);
}

/// A fashion week.
class SampleFashionWeek {
  const SampleFashionWeek({
    required this.id,
    required this.name,
    required this.city,
    required this.first,
    required this.last,
    required this.still,
  });

  final String id;
  final String name;
  final String city;
  final DateTime first;
  final DateTime last;
  final String still;
}

/// The streams: one live now, one upcoming (the Aso Oke runway), one replay.
const List<SampleLiveStream> sampleLiveStreams = <SampleLiveStream>[
  SampleLiveStream(
    id: 'live-zainab-fittings',
    host: 'atelier.zainab',
    title: 'Ankara Fittings Live',
    state: 'live',
    still: 'ivory-mermaid-gown',
    watching: 1200,
    peak: 1850,
    lookPostId: 'post-kola-ankara-suit',
  ),
  SampleLiveStream(
    id: 'live-ade-runway',
    host: 'house.of.ade',
    title: 'Aso Oke Runway',
    state: 'upcoming',
    still: 'royal-agbada',
    watching: 0,
    peak: 0,
    startsInMinutes: 560,
    eventId: 'evt-aso-oke-runway',
  ),
  SampleLiveStream(
    id: 'live-kola-replay',
    host: 'kola.studio',
    title: 'Suit Fitting Replay',
    state: 'replay',
    still: 'agbada-suit',
    watching: 4300,
    peak: 4300,
    lookPostId: 'post-kola-ankara-suit',
  ),
];

/// The events.
const List<SampleEvent> sampleEvents = <SampleEvent>[
  SampleEvent(
    id: 'evt-aso-oke-runway',
    title: 'Aso Oke Runway',
    host: 'house.of.ade',
    still: 'royal-agbada',
    startsIn: Duration(minutes: 560),
    venue: 'Eko Hotel',
    city: 'Lagos',
    going: 86,
  ),
  SampleEvent(
    id: 'evt-afw-showcase',
    title: 'Africa Fashion Week Showcase',
    host: 'atelier.zainab',
    still: 'kente-dress',
    startsIn: Duration(days: 7, hours: 10),
    venue: 'Transcorp Hilton',
    city: 'Abuja',
    going: 412,
    fashionWeekId: 'fw-afw-nigeria',
  ),
  SampleEvent(
    id: 'evt-afw-bridal',
    title: 'Bridal Night',
    host: 'maisonbisi',
    still: 'bridal-gown',
    startsIn: Duration(days: 8, hours: 9),
    venue: 'Transcorp Hilton',
    city: 'Abuja',
    going: 263,
    fashionWeekId: 'fw-afw-nigeria',
  ),
];

/// The fashion weeks (the Empty state stays drawn for a viewer with none).
final List<SampleFashionWeek> sampleFashionWeeks = <SampleFashionWeek>[
  SampleFashionWeek(
    id: 'fw-afw-nigeria',
    name: 'Africa Fashion Week Nigeria',
    city: 'Abuja',
    first: DateTime(2026, 12, 12),
    last: DateTime(2026, 12, 13, 23, 59),
    still: 'kente-dress',
  ),
  SampleFashionWeek(
    id: 'fw-lagos-2027',
    name: 'Lagos Fashion Week',
    city: 'Lagos',
    first: DateTime(2027, 10, 27),
    last: DateTime(2027, 10, 30, 23, 59),
    still: 'royal-agbada',
  ),
];
