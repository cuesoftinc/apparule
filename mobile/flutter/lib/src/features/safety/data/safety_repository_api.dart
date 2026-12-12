import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:dio/dio.dart';

/// The real safety calls over `/api/v1` (api.md §2.3): reports, blocks and
/// the blocked list; the messaging restriction is `messaging_restricted_until`
/// on `GET /me`, Ask for Review is `POST /me/restriction/review`, and Under
/// Review reads `GET /me/under-review/{id}`. The API tells a blocked person
/// nothing.
class SafetyRepositoryApi implements SafetyRepository {
  SafetyRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<void> report(
    ReportSubject subject,
    ReportReason reason, {
    String? detail,
  }) => mapApiErrors(
    () => _dio.post<void>(
      '/api/v1/reports',
      data: <String, Object?>{
        'subject_kind': _wireKind(subject),
        'subject_id': _wireId(subject),
        'reason': reason.wireName,
        if (detail != null && detail.isNotEmpty) 'detail': detail,
      },
    ),
  );

  @override
  Future<void> block(String username, {ReportSubject? from}) => mapApiErrors(
    () => _dio.post<void>(
      '/api/v1/blocks/$username',
      data: from == null
          ? null
          : <String, Object?>{
              'from_kind': _wireKind(from),
              'from_id': _wireId(from),
            },
    ),
  );

  // A live chat line goes out as subject live with a live_comment: id.
  static String _wireKind(ReportSubject subject) =>
      subject.kind == ReportSubjectKind.liveComment
      ? ReportSubjectKind.live.name
      : subject.kind.name;

  static String _wireId(ReportSubject subject) =>
      subject.kind == ReportSubjectKind.liveComment
      ? 'live_comment:${subject.id}'
      : subject.id;

  @override
  Future<void> unblock(String username) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/blocks/$username'));

  @override
  Future<bool> isBlocked(String username) => mapApiErrors(() async {
    final rows = await fetchAll(_dio, '/api/v1/blocks');
    return rows.any(
      (row) => AccountRef.fromJson(mapOf(row['account'])).username == username,
    );
  });

  @override
  Future<PagedPage<BlockedAccount>> blockedPage({String? cursor}) =>
      mapApiErrors(() async {
        final page = await fetchPage(
          _dio,
          '/api/v1/blocks',
          cursor: cursor,
          limit: 20,
        );
        return PagedPage<BlockedAccount>(<BlockedAccount>[
          for (final row in page.items)
            _blockedAccount(
              AccountRef.fromJson(mapOf(row['account'])),
              row['blocked_at'],
            ),
        ], page.nextCursor);
      });

  BlockedAccount _blockedAccount(AccountRef account, Object? at) =>
      BlockedAccount(
        username: account.username,
        displayName: account.displayName,
        avatarUrl: account.avatarUrl,
        blockedAt: at is String ? DateTime.parse(at).toLocal() : DateTime.now(),
      );

  @override
  Future<MessagingRestriction?> restrictionFor(String username) =>
      mapApiErrors(() async {
        final me = await _dio.get<Map<String, dynamic>>('/api/v1/me');
        final until = me.data?['messaging_restricted_until'] as String?;
        return until == null
            ? null
            : MessagingRestriction(until: DateTime.parse(until).toLocal());
      });

  @override
  Future<List<ReviewItem>> underReview() => mapApiErrors(() async {
    final rows = await fetchAll(_dio, '/api/v1/me/under-review');
    return <ReviewItem>[for (final json in rows) _reviewItem(json)];
  });

  ReviewItem _reviewItem(Map<String, dynamic> json) => ReviewItem(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    postedAt: DateTime.parse(json['posted_at'] as String).toLocal(),
    imageUrl: json['thumb_url'] as String?,
    story: json['kind'] == 'story',
    step: (json['step'] as num?)?.toInt() ?? 2,
    steps: (json['steps'] as num?)?.toInt() ?? 4,
  );

  @override
  Future<ReviewItem> reviewItem(String id) => mapApiErrors(() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/me/under-review/$id',
      );
      return _reviewItem(response.data!);
    } on DioException catch (error) {
      // Someone else's item and a missing one answer the same: not yours.
      if (error.response?.statusCode == 404) throw NoAccessError('not yours');
      rethrow;
    }
  });

  @override
  Future<void> askForReview() =>
      mapApiErrors(() => _dio.post<void>('/api/v1/me/restriction/review'));
}
