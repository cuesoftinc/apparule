import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The list feed (Home): Following and For You, paged, with the sponsored
/// slot after the third card and then one in five.
abstract class FeedRepository {
  Future<List<FeedItem>> following({int page = 0});

  Future<List<FeedItem>> forYou({int page = 0});
}

/// Overridden per entrypoint (di.dart).
final feedRepositoryProvider = Provider<FeedRepository>(
  (ref) => throw UnimplementedError(
    'feedRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
