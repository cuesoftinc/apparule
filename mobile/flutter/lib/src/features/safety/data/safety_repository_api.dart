import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:dio/dio.dart';

/// The real safety calls over `/api/v1` (api.md §2.10): reports, blocks and
/// the blocked list. The API tells a blocked person nothing and has no
/// messaging-restriction read, so [restrictionFor] answers none.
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
        'subject_kind': subject.kind.name,
        'subject_id': subject.id,
        'reason': reason.wireName,
        if (detail != null && detail.isNotEmpty) 'detail': detail,
      },
    ),
  );

  @override
  Future<void> block(String username) =>
      mapApiErrors(() => _dio.post<void>('/api/v1/blocks/$username'));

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
  Future<MessagingRestriction?> restrictionFor(String username) async => null;
}
