import 'package:apparule/src/features/messaging/presentation/message_cards.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Stories extends Mock implements StoryRepository {}

StoryItem _item(String id, String author) => StoryItem(
  id: id,
  author: author,
  displayName: author,
  avatarAsset: '',
  mediaAsset: 'https://media.example/stories/$id.jpg',
  createdAt: DateTime(2026, 12, 7),
  expiresAt: DateTime(2026, 12, 8),
);

/// A Story Reply still is the replied-to item of the story's author: the
/// signed-in account for a reply it received, the other member for one it
/// sent.
void main() {
  late _Stories stories;
  late ProviderContainer container;

  setUp(() {
    stories = _Stories();
    when(() => stories.group('ada.okafor')).thenAnswer(
      (_) async => StoryGroup(
        username: 'ada.okafor',
        items: <StoryItem>[_item('s-own', 'ada.okafor')],
      ),
    );
    when(() => stories.group('obi.nnamdi')).thenAnswer(
      (_) async => StoryGroup(
        username: 'obi.nnamdi',
        items: <StoryItem>[_item('s-obi', 'obi.nnamdi')],
      ),
    );
    container = ProviderContainer(
      overrides: [
        storyRepositoryProvider.overrideWithValue(stories),
        signedInViewerProvider.overrideWith(
          (ref) async => const SignedInViewer(
            username: 'ada.okafor',
            displayName: 'Ada Okafor',
            isDesigner: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<String?> still(StoryReplyRef key) {
    final subscription = container.listen(
      storyReplyStillProvider(key).future,
      (_, _) {},
    );
    addTearDown(subscription.close);
    return subscription.read();
  }

  test("a received reply shows the signed-in account's own story", () async {
    expect(
      await still((itemId: 's-own', author: null)),
      'https://media.example/stories/s-own.jpg',
    );
    verify(() => stories.group('ada.okafor')).called(1);
  });

  test("a sent reply shows the other member's story", () async {
    expect(
      await still((itemId: 's-obi', author: 'obi.nnamdi')),
      'https://media.example/stories/s-obi.jpg',
    );
    verify(() => stories.group('obi.nnamdi')).called(1);
    verifyNever(() => stories.group('ada.okafor'));
  });

  test('an expired story has no still', () async {
    expect(await still((itemId: 's-gone', author: 'obi.nnamdi')), isNull);
  });

  test('a reply with no known author reads nobody', () async {
    expect(await still((itemId: 's-obi', author: '')), isNull);
    verifyNever(() => stories.group(any()));
  });
}
