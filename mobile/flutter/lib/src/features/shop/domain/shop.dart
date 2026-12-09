import 'package:flutter/foundation.dart';

/// One ready-made item of a designer's connected Cueprise store.
@immutable
class ShopItem {
  const ShopItem({
    required this.id,
    required this.name,
    required this.imageUrl,
    required this.url,
    this.priceMinor,
    this.currency,
  });

  final String id;
  final String name;
  final String imageUrl;

  /// The item on the store's own storefront.
  final String url;
  final int? priceMinor;
  final String? currency;
}

/// A profile's Shop tab: the connected store and its items.
@immutable
class Shop {
  const Shop({
    this.connected = false,
    this.storeName = '',
    this.storefrontUrl = '',
    this.items = const <ShopItem>[],
  });

  factory Shop.fromJson(Map<String, dynamic> json) {
    final store = json['store'] as Map<String, dynamic>? ?? const {};
    return Shop(
      connected: json['connected'] == true,
      storeName: store['name'] as String? ?? '',
      storefrontUrl: store['storefront_url'] as String? ?? '',
      items: <ShopItem>[
        for (final raw in json['items'] as List<dynamic>? ?? const <dynamic>[])
          if (raw is Map<String, dynamic>)
            ShopItem(
              id: raw['id'] as String? ?? '',
              name: raw['name'] as String? ?? '',
              imageUrl: raw['image_url'] as String? ?? '',
              url: raw['url'] as String? ?? '',
              priceMinor:
                  ((raw['price'] as Map<String, dynamic>?)?['amount_minor']
                          as num?)
                      ?.toInt(),
              currency:
                  (raw['price'] as Map<String, dynamic>?)?['currency']
                      as String?,
            ),
      ],
    );
  }

  final bool connected;
  final String storeName;
  final String storefrontUrl;
  final List<ShopItem> items;
}

/// Why a store would not connect.
class ShopConnectException implements Exception {
  const ShopConnectException(this.message);
  final String message;
}
