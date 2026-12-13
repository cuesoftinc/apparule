import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/features/shop/domain/shop.dart';

/// Test data for dev builds: one store with six items.
class ShopRepositoryFake implements ShopRepository {
  Shop? _mine;

  static const Shop _sample = Shop(
    connected: true,
    storeName: 'Ayoni Atelier',
    storefrontUrl: 'https://shop.example.com',
    items: <ShopItem>[
      ShopItem(
        id: 's1',
        name: 'Lace Top',
        imageUrl: '',
        url: 'https://shop.example.com/shop/lace-top',
        priceMinor: 1500000,
        currency: 'NGN',
      ),
      ShopItem(
        id: 's2',
        name: 'Ankara Wrap Skirt',
        imageUrl: '',
        url: 'https://shop.example.com/shop/ankara-wrap-skirt',
        priceMinor: 1200000,
        currency: 'NGN',
      ),
    ],
  );

  @override
  Future<Shop> shopOf(String username) async =>
      username == 'ada' || _mine != null ? (_mine ?? _sample) : const Shop();

  @override
  Future<Shop> mine() async => _mine ?? const Shop();

  @override
  Future<Shop> connect({required String apiUrl, String? storefrontUrl}) async {
    if (!apiUrl.startsWith('https://') || apiUrl.contains('nowhere')) {
      throw const ShopConnectException(
        'That address does not answer like a Cueprise store',
      );
    }
    return _mine = _sample;
  }

  @override
  Future<void> disconnect() async => _mine = null;
}
