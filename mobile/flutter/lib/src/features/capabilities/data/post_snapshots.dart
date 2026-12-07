import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The key of `GET /api/v1/capabilities` that says a post may carry the
/// vault's measurement snapshot (docs/pages.md C15). The server does not
/// report it today.
const String postsSnapshotCapability = 'posts_snapshot';

/// Whether the composer offers the Attach Measurement Snapshot toggle and
/// sends its value. The fakes accept a snapshot; `API_URL` runs swap in
/// [fetchPostsAcceptSnapshot] (di.dart). While the answer is loading the
/// toggle is absent.
final FutureProvider<bool> postsAcceptSnapshotProvider =
    FutureProvider.autoDispose<bool>((ref) async => true);

/// True only when the server's capabilities report answers
/// `posts_snapshot: true`; a missing key, any other value or a failed read
/// is false, so the toggle never shows on a server that cannot keep it.
Future<bool> fetchPostsAcceptSnapshot(Dio dio) async {
  try {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/capabilities',
    );
    return response.data?[postsSnapshotCapability] == true;
  } on Object {
    return false;
  }
}
