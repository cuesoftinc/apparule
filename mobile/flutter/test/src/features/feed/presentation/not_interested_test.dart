import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/gated_post_repository.dart';
import '../../../../helpers/in_memory_persistence.dart';

const _postId = 'post-adaora-lace-aso-ebi';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GatedPostRepository repository;
  late ProviderContainer container;

  NotInterestedPosts hidden() =>
      container.read(notInterestedPostsProvider.notifier);
  Set<String> shown() => container.read(notInterestedPostsProvider);
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() {
    repository = GatedPostRepository();
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: repository,
      ),
    );
    addTearDown(container.dispose);
    // Keep the provider alive across reads.
    container.listen(notInterestedPostsProvider, (_, _) {});
  });

  test('hides before the server answers and sends the wanted state', () async {
    final sending = hidden().hide(_postId);

    expect(shown(), contains(_postId));
    await flush();
    expect(repository.sent, <String>['not-interested:true']);

    repository.open();
    await sending;
    expect(shown(), contains(_postId));
    expect(repository.notInterestedPostIds, contains(_postId));
  });

  test('Undo restores the post in place and tells the server', () async {
    repository.open();
    await hidden().hide(_postId);

    await hidden().restore(_postId);

    expect(shown(), isNot(contains(_postId)));
    expect(repository.sent, <String>[
      'not-interested:true',
      'not-interested:false',
    ]);
    expect(repository.notInterestedPostIds, isEmpty);
  });

  test(
    'an Undo while the hide flies settles on the last wanted state',
    () async {
      final hiding = hidden().hide(_postId);
      final undoing = hidden().restore(_postId);
      await flush();

      repository.open();
      await Future.wait(<Future<void>>[hiding, undoing]);

      expect(shown(), isEmpty);
      expect(repository.sent, <String>[
        'not-interested:true',
        'not-interested:false',
      ]);
      expect(repository.notInterestedPostIds, isEmpty);
    },
  );

  test('a failed send puts the post back', () async {
    repository.failAfterGate = Exception('offline');
    final sending = hidden().hide(_postId);
    expect(shown(), contains(_postId));

    repository.open();
    await expectLater(sending, throwsException);

    expect(shown(), isEmpty);
  });

  test('the lists drop what is hidden and keep the rest', () {
    final kept = withoutNotInterested<String>(
      <String>['a', 'b', 'c'],
      <String>{'b'},
      (id) => id,
    );
    expect(kept, <String>['a', 'c']);
  });
}
