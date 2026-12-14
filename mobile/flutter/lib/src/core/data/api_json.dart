import 'package:dio/dio.dart';

/// One account as every social payload names it (`AccountRef` in the
/// OpenAPI): the id the writes need and the username the screens show.
class AccountRef {
  const AccountRef({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.isDesigner = false,
    this.verified = false,
    this.pressVerified = false,
    this.buyerVerified = false,
  });

  factory AccountRef.fromJson(Map<String, dynamic> json) => AccountRef(
    id: json['id'] as String,
    username: json['username'] as String,
    displayName: json['display_name'] as String? ?? json['username'] as String,
    avatarUrl: json['avatar_url'] as String?,
    isDesigner: json['is_designer'] as bool? ?? false,
    verified: json['verified'] as bool? ?? false,
    pressVerified: json['press_verified'] as bool? ?? false,
    buyerVerified: json['buyer_verified'] as bool? ?? false,
  );

  /// The account in [value], or null when the field is absent.
  static AccountRef? maybe(Object? value) =>
      value is Map<String, dynamic> ? AccountRef.fromJson(value) : null;

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final bool isDesigner;
  final bool verified;

  /// Holds the press role and staff verified it (`press_verified`).
  final bool pressVerified;

  /// Holds the buyer role and staff verified it (`buyer_verified`).
  final bool buyerVerified;

  /// The avatar as the domain models carry it: the served URL, or empty.
  String get avatar => avatarUrl ?? '';
}

/// A JSON object field as a map, or an empty one when it is missing.
Map<String, dynamic> mapOf(Object? value) =>
    value is Map<String, dynamic> ? value : const <String, dynamic>{};

/// A JSON list field as maps, or an empty list when it is missing.
List<Map<String, dynamic>> listOf(Object? value) => <Map<String, dynamic>>[
  if (value is List<dynamic>)
    for (final item in value)
      if (item is Map<String, dynamic>) item,
];

/// Parses an RFC 3339 timestamp field into the viewer's local time zone.
DateTime timeOf(Object? value) => DateTime.parse(value! as String).toLocal();

/// One page of a cursor-paged list: its items and the cursor of the next page
/// (null on the last).
class JsonPage {
  const JsonPage(this.items, this.nextCursor);

  final List<Map<String, dynamic>> items;
  final String? nextCursor;
}

/// Reads one page of [path] (`items` and `next_cursor`).
Future<JsonPage> fetchPage(
  Dio dio,
  String path, {
  Map<String, Object?> query = const <String, Object?>{},
  String? cursor,
  int limit = 50,
}) async {
  final response = await dio.get<Map<String, dynamic>>(
    path,
    queryParameters: <String, Object?>{
      ...query,
      'limit': limit,
      'cursor': ?cursor,
    },
  );
  final data = response.data ?? const <String, dynamic>{};
  return JsonPage(listOf(data['items']), data['next_cursor'] as String?);
}

/// Every item of a cursor-paged list, following `next_cursor` up to
/// [maxPages] pages.
Future<List<Map<String, dynamic>>> fetchAll(
  Dio dio,
  String path, {
  Map<String, Object?> query = const <String, Object?>{},
  int limit = 50,
  int maxPages = 5,
}) async {
  final items = <Map<String, dynamic>>[];
  String? cursor;
  for (var page = 0; page < maxPages; page++) {
    final result = await fetchPage(
      dio,
      path,
      query: query,
      cursor: cursor,
      limit: limit,
    );
    items.addAll(result.items);
    cursor = result.nextCursor;
    if (cursor == null) break;
  }
  return items;
}
