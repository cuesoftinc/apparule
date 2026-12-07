import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ads_screens_test.dart' show open;

void main() {
  testWidgets('a designer reaches the Ads Manager from Settings', (
    tester,
  ) async {
    await open(tester, '/settings');
    expect(find.text('Ads'), findsOneWidget);
    await tester.ensureVisible(find.text('Ads'));
    await tester.tap(find.text('Ads'));
    await tester.pumpAndSettle();
    expect(find.text('Your Campaigns'), findsOneWidget);
  });

  testWidgets('a shopper sees no Ads row in Settings', (tester) async {
    await open(tester, '/settings', persona: ViewerPersona.shopper);
    expect(find.text('Ads'), findsNothing);
  });

  group('the posts a designer can promote', () {
    Future<int> countFor(String username, {bool onlyOwn = true}) async {
      final container = ProviderContainer(
        overrides: [
          adsRepositoryProvider.overrideWithValue(
            AdsRepositoryFake(viewer: username),
          ),
          postRepositoryProvider.overrideWithValue(PostRepositoryFake()),
        ],
      );
      addTearDown(container.dispose);
      final posts = await container.read(adsOwnPostsProvider.future);
      expect(posts.every((p) => p.designer.username == username), isTrue);
      return posts.length;
    }

    test('come from the account the ads repository names', () async {
      expect(await countFor('maisonadaora'), greaterThan(0));
    });

    test('are none for an account that is not a designer', () async {
      expect(await countFor('temi.adeyemi'), 0);
    });
  });
}
