import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A ticketed show the viewer holds no ticket for: a no-access refusal that
/// names the event to buy a ticket from.
class LiveTicketRequired extends NoAccessError {
  LiveTicketRequired(super.message, {this.eventId, this.title = ''})
    : super(reason: 'ticket_required');

  final String? eventId;
  final String title;
}

/// A live show beyond the room: its running order, its clips and who a host
/// lets in (api.md §2.9, live at scale).
abstract class LiveScaleRepository {
  /// The show's looks in running order; empty when it lists none.
  Future<List<LiveLook>> looks(String streamId);

  /// Makes [lookId] the look on the runway now (the host).
  Future<void> showLook(String streamId, String lookId);

  /// Clips [startS] to [endS] of the stream (the host).
  Future<LiveHighlight> clip(
    String streamId, {
    required int startS,
    required int endS,
  });

  Future<List<LiveHighlight>> highlights(String streamId);

  /// Posts a ready clip as a reel.
  Future<void> postHighlight(String streamId, String highlightId);

  /// Sets who may watch before the show goes live.
  Future<void> setAccess(String streamId, LiveAccess access);
}

/// The calls over `/api/v1/live/{id}/...`.
class LiveScaleRepositoryApi implements LiveScaleRepository {
  LiveScaleRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<List<LiveLook>> looks(String streamId) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/live/$streamId/looks',
    );
    return <LiveLook>[
      for (final json in listOf(response.data?['items']))
        liveLookFromJson(json),
    ];
  });

  @override
  Future<void> showLook(String streamId, String lookId) => mapApiErrors(
    () => _dio.post<void>('/api/v1/live/$streamId/looks/$lookId/show'),
  );

  @override
  Future<LiveHighlight> clip(
    String streamId, {
    required int startS,
    required int endS,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/$streamId/highlights',
      data: <String, Object?>{'start_s': startS, 'end_s': endS},
    );
    return liveHighlightFromJson(response.data!);
  });

  @override
  Future<List<LiveHighlight>> highlights(String streamId) =>
      mapApiErrors(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '/api/v1/live/$streamId/highlights',
        );
        return <LiveHighlight>[
          for (final json in listOf(response.data?['items']))
            liveHighlightFromJson(json),
        ];
      });

  @override
  Future<void> postHighlight(String streamId, String highlightId) =>
      mapApiErrors(
        () => _dio.post<void>(
          '/api/v1/live/$streamId/highlights/$highlightId/post',
        ),
      );

  @override
  Future<void> setAccess(String streamId, LiveAccess access) => mapApiErrors(
    () => _dio.patch<void>(
      '/api/v1/live/$streamId/settings',
      data: <String, Object?>{'access': access.name},
    ),
  );
}

/// One look of a running order.
LiveLook liveLookFromJson(Map<String, dynamic> json) => LiveLook(
  id: json['id'] as String,
  postId: json['post_id'] as String,
  caption: json['caption'] as String? ?? '',
  designerName: AccountRef.fromJson(mapOf(json['designer'])).displayName,
  coverUrl: json['cover_url'] as String?,
  priceMinor: (json['price_minor'] as num?)?.toInt(),
  currency: json['currency'] as String?,
  current: json['current'] as bool? ?? false,
);

/// One highlight.
LiveHighlight liveHighlightFromJson(Map<String, dynamic> json) => LiveHighlight(
  id: json['id'] as String,
  startS: (json['start_s'] as num?)?.toInt() ?? 0,
  endS: (json['end_s'] as num?)?.toInt() ?? 0,
  automatic: json['source'] == 'auto',
  caption: json['caption'] as String? ?? '',
  status: switch (json['status']) {
    'ready' => HighlightStatus.ready,
    'posting' => HighlightStatus.posting,
    'posted' => HighlightStatus.posted,
    'failed' => HighlightStatus.failed,
    _ => HighlightStatus.requested,
  },
);

/// The room's load as the domain value.
LiveLoad liveLoadFromJson(Object? raw) {
  final json = mapOf(raw);
  if (json.isEmpty) return LiveLoad.normal;
  return LiveLoad(
    level: switch (json['level']) {
      'busy' => LiveLoadLevel.busy,
      'heavy' => LiveLoadLevel.heavy,
      'overflow' => LiveLoadLevel.overflow,
      _ => LiveLoadLevel.normal,
    },
    chat: switch (json['chat']) {
      'followers' => LiveChatMode.followers,
      'closed' => LiveChatMode.closed,
      _ => LiveChatMode.open,
    },
    pollCommentsMs: (json['poll_comments_ms'] as num?)?.toInt() ?? 3000,
    slowModeS: (json['slow_mode_s'] as num?)?.toInt() ?? 3,
  );
}

/// A show's looks in memory: where no API runs, and the default of tests.
class LiveScaleRepositoryFake implements LiveScaleRepository {
  LiveScaleRepositoryFake({
    List<LiveLook> looks = const <LiveLook>[],
    List<LiveHighlight> highlights = const <LiveHighlight>[],
  }) : _looks = List<LiveLook>.of(looks),
       _highlights = List<LiveHighlight>.of(highlights);

  final List<LiveLook> _looks;
  final List<LiveHighlight> _highlights;
  final List<String> shown = <String>[];
  final List<(int, int)> clips = <(int, int)>[];
  final List<String> posted = <String>[];
  LiveAccess access = LiveAccess.free;

  @override
  Future<List<LiveLook>> looks(String streamId) async =>
      List<LiveLook>.unmodifiable(_looks);

  @override
  Future<void> showLook(String streamId, String lookId) async {
    shown.add(lookId);
    for (var i = 0; i < _looks.length; i++) {
      final l = _looks[i];
      _looks[i] = LiveLook(
        id: l.id,
        postId: l.postId,
        caption: l.caption,
        designerName: l.designerName,
        coverUrl: l.coverUrl,
        priceMinor: l.priceMinor,
        currency: l.currency,
        current: l.id == lookId,
      );
    }
  }

  @override
  Future<LiveHighlight> clip(
    String streamId, {
    required int startS,
    required int endS,
  }) async {
    clips.add((startS, endS));
    final made = LiveHighlight(
      id: 'hl-${_highlights.length + 1}',
      startS: startS,
      endS: endS,
      status: HighlightStatus.requested,
    );
    _highlights.add(made);
    return made;
  }

  @override
  Future<List<LiveHighlight>> highlights(String streamId) async =>
      List<LiveHighlight>.unmodifiable(_highlights);

  @override
  Future<void> postHighlight(String streamId, String highlightId) async {
    posted.add(highlightId);
  }

  @override
  Future<void> setAccess(String streamId, LiveAccess value) async {
    access = value;
  }
}

/// Overridden with the API repository by the app's wiring; tests and runs with
/// no API read an empty running order.
final liveScaleRepositoryProvider = Provider<LiveScaleRepository>(
  (ref) => LiveScaleRepositoryFake(),
);

/// The running order the sample (fake) runs show: three looks of the sample
/// posts, the second on the runway now.
const List<LiveLook> sampleRunwayLooks = <LiveLook>[
  LiveLook(
    id: 'look-1',
    postId: 'post-marchetti-agbada-suit',
    caption: 'Agbada Suit',
    designerName: 'Marchetti',
    priceMinor: 24000,
    currency: 'GBP',
  ),
  LiveLook(
    id: 'look-2',
    postId: 'post-ifeoma-lace-gown',
    caption: 'Lace Gown',
    designerName: 'Ifeoma',
    priceMinor: 18500,
    currency: 'GBP',
    current: true,
  ),
  LiveLook(
    id: 'look-3',
    postId: 'post-kemi-lace-asoebi',
    caption: 'Lace Aso Ebi',
    designerName: 'Kemi',
    currency: 'GBP',
  ),
];
