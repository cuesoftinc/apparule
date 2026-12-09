import 'package:apparule/src/features/shop/data/shop_repository_fake.dart';
import 'package:apparule/src/features/shop/domain/shop.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// A designer's connected Cueprise store: the Shop tab of their profile and
/// the connect screen in the designer studio.
abstract class ShopRepository {
  /// A designer's Shop tab; [Shop.connected] is false before one is connected.
  Future<Shop> shopOf(String username);

  /// The signed-in designer's own connection.
  Future<Shop> mine();

  /// Connects the store at [apiUrl] (the https address of its storefront API).
  Future<Shop> connect({required String apiUrl, String? storefrontUrl});

  Future<void> disconnect();
}

/// The API implementation: `GET /profiles/{u}/shop` and
/// `GET|PUT|DELETE /designer/cueprise-store`.
class ShopRepositoryApi implements ShopRepository {
  ShopRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<Shop> shopOf(String username) async => Shop.fromJson(
    (await _dio.get<Map<String, dynamic>>(
      '/api/v1/profiles/${Uri.encodeComponent(username)}/shop',
    )).data!,
  );

  @override
  Future<Shop> mine() async => Shop.fromJson(
    (await _dio.get<Map<String, dynamic>>(
      '/api/v1/designer/cueprise-store',
    )).data!,
  );

  @override
  Future<Shop> connect({required String apiUrl, String? storefrontUrl}) async {
    try {
      await _dio.put<Map<String, dynamic>>(
        '/api/v1/designer/cueprise-store',
        data: <String, dynamic>{
          'api_url': apiUrl,
          if (storefrontUrl != null && storefrontUrl.isNotEmpty)
            'storefront_url': storefrontUrl,
        },
      );
    } on DioException catch (e) {
      final error = (e.response?.data as Map<String, dynamic>?)?['error'];
      throw ShopConnectException(
        (error as Map<String, dynamic>?)?['message'] as String? ??
            'The store could not be connected',
      );
    }
    return mine();
  }

  @override
  Future<void> disconnect() async {
    await _dio.delete<void>('/api/v1/designer/cueprise-store');
  }
}

final Provider<ShopRepository> shopRepositoryProvider =
    Provider<ShopRepository>((ref) => ShopRepositoryFake());

/// A designer's Shop tab.
final FutureProviderFamily<Shop, String> shopProvider = FutureProvider
    .autoDispose
    .family<Shop, String>(
      (ref, username) => ref.watch(shopRepositoryProvider).shopOf(username),
    );
