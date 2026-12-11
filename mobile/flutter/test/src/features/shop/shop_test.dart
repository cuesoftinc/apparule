import 'package:apparule/src/features/shop/data/shop_repository_fake.dart';
import 'package:apparule/src/features/shop/domain/shop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a shop reads its store and items from the API shape', () {
    final shop = Shop.fromJson(const <String, dynamic>{
      'connected': true,
      'store': <String, dynamic>{
        'name': 'Ayoni',
        'storefront_url': 'https://shop.example.com',
      },
      'items': <dynamic>[
        <String, dynamic>{
          'id': 'p1',
          'name': 'Lace Top',
          'image_url': 'https://cdn.example.com/a.jpg',
          'url': 'https://shop.example.com/shop/lace-top',
          'price': <String, dynamic>{'amount_minor': 1500, 'currency': 'NGN'},
        },
      ],
    });
    expect(shop.connected, isTrue);
    expect(shop.items.single.url, endsWith('/shop/lace-top'));
    expect(shop.items.single.priceMinor, 1500);
    expect(const Shop().connected, isFalse);
  });

  test(
    'connecting needs a store that answers; disconnecting clears it',
    () async {
      final repo = ShopRepositoryFake();
      await expectLater(
        repo.connect(apiUrl: 'http://nope'),
        throwsA(isA<ShopConnectException>()),
      );
      expect(
        (await repo.connect(apiUrl: 'https://api.shop.example.com')).connected,
        isTrue,
      );
      expect((await repo.mine()).connected, isTrue);
      await repo.disconnect();
      expect((await repo.mine()).connected, isFalse);
    },
  );
}
