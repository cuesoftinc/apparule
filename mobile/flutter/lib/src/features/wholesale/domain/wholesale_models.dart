import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';

enum StoreType {
  retailBuyer('retail_buyer'),
  boutique('boutique');

  const StoreType(this.wire);

  final String wire;

  static StoreType parse(Object? value) => StoreType.values.firstWhere(
    (t) => t.wire == value,
    orElse: () => StoreType.boutique,
  );
}

/// A retail buyer's or boutique's store details and check.
class BuyerProfile {
  const BuyerProfile({
    required this.storeName,
    this.storeType = StoreType.boutique,
    this.city = '',
    this.country = '',
    this.website = '',
    this.about = '',
    this.verification = const Verification(),
  });

  factory BuyerProfile.fromJson(Map<String, dynamic> json) => BuyerProfile(
    storeName: json['store_name'] as String? ?? '',
    storeType: StoreType.parse(json['store_type']),
    city: json['city'] as String? ?? '',
    country: json['country'] as String? ?? '',
    website: json['website'] as String? ?? '',
    about: json['about'] as String? ?? '',
    verification: Verification.fromJson(
      json['verification'] as Map<String, dynamic>? ?? const {},
    ),
  );

  final String storeName;
  final StoreType storeType;
  final String city;
  final String country;
  final String website;
  final String about;
  final Verification verification;

  Map<String, Object?> toJson() => <String, Object?>{
    'store_name': storeName,
    'store_type': storeType.wire,
    'city': city,
    'country': country,
    'website': website,
    'about': about,
  };
}

/// What a designer offers buyers.
class WholesaleTerms {
  const WholesaleTerms({
    this.enabled = false,
    this.minOrderUnits = 1,
    this.minOrderMinor,
    this.currency,
    this.leadTimeDays = 30,
    this.terms = '',
  });

  factory WholesaleTerms.fromJson(Map<String, dynamic> json) => WholesaleTerms(
    enabled: json['enabled'] as bool? ?? false,
    minOrderUnits: (json['min_order_units'] as num?)?.toInt() ?? 1,
    minOrderMinor: (json['min_order_minor'] as num?)?.toInt(),
    currency: json['currency'] as String?,
    leadTimeDays: (json['lead_time_days'] as num?)?.toInt() ?? 30,
    terms: json['terms'] as String? ?? '',
  );

  final bool enabled;
  final int minOrderUnits;
  final int? minOrderMinor;
  final String? currency;
  final int leadTimeDays;
  final String terms;

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'min_order_units': minOrderUnits,
    'min_order_minor': minOrderMinor,
    'currency': currency,
    'lead_time_days': leadTimeDays,
    'terms': terms,
  };
}

/// A look offered wholesale; [priceMinor] is null while prices are locked.
class WholesaleLook {
  const WholesaleLook({
    required this.postId,
    required this.caption,
    required this.currency,
    required this.minUnits,
    this.priceMinor,
    this.imageUrl,
    this.visible = true,
  });

  factory WholesaleLook.fromJson(Map<String, dynamic> json) => WholesaleLook(
    postId: json['post_id'] as String,
    caption: json['caption'] as String? ?? '',
    currency: json['currency'] as String? ?? '',
    minUnits: (json['min_units'] as num?)?.toInt() ?? 1,
    priceMinor: (json['price_minor'] as num?)?.toInt(),
    imageUrl: json['image_url'] as String?,
    visible: json['visible'] as bool? ?? true,
  );

  final String postId;
  final String caption;
  final String currency;
  final int minUnits;
  final int? priceMinor;
  final String? imageUrl;
  final bool visible;
}

/// The buyer's view of a designer's collection.
class WholesaleCollection {
  const WholesaleCollection({
    required this.designerName,
    required this.terms,
    required this.looks,
    required this.pricesLocked,
  });

  factory WholesaleCollection.fromJson(Map<String, dynamic> json) =>
      WholesaleCollection(
        designerName:
            (json['designer'] as Map<String, dynamic>?)?['display_name']
                as String? ??
            '',
        terms: WholesaleTerms.fromJson(
          json['terms'] as Map<String, dynamic>? ?? const {},
        ),
        looks: <WholesaleLook>[
          for (final look in json['looks'] as List<dynamic>? ?? const [])
            if (look is Map<String, dynamic>) WholesaleLook.fromJson(look),
        ],
        pricesLocked: json['prices_locked'] as bool? ?? true,
      );

  final String designerName;
  final WholesaleTerms terms;
  final List<WholesaleLook> looks;
  final bool pricesLocked;
}

/// The designer's priced answer inside a thread.
class WholesaleQuote {
  const WholesaleQuote({
    required this.minUnits,
    required this.unitPriceMinor,
    required this.currency,
    required this.leadTimeDays,
  });

  factory WholesaleQuote.fromJson(Map<String, dynamic> json) => WholesaleQuote(
    minUnits: (json['min_units'] as num).toInt(),
    unitPriceMinor: (json['unit_price_minor'] as num).toInt(),
    currency: json['currency'] as String,
    leadTimeDays: (json['lead_time_days'] as num).toInt(),
  );

  final int minUnits;
  final int unitPriceMinor;
  final String currency;
  final int leadTimeDays;

  Map<String, Object?> toJson() => <String, Object?>{
    'min_units': minUnits,
    'unit_price_minor': unitPriceMinor,
    'currency': currency,
    'lead_time_days': leadTimeDays,
  };
}

class InquiryMessage {
  const InquiryMessage({
    required this.id,
    required this.senderId,
    required this.body,
    required this.createdAt,
    this.quote,
  });

  factory InquiryMessage.fromJson(Map<String, dynamic> json) => InquiryMessage(
    id: json['id'] as String,
    senderId: json['sender_id'] as String,
    body: json['body'] as String? ?? '',
    createdAt: DateTime.parse(json['created_at'] as String),
    quote: json['quote'] is Map<String, dynamic>
        ? WholesaleQuote.fromJson(json['quote'] as Map<String, dynamic>)
        : null,
  );

  final String id;
  final String senderId;
  final String body;
  final DateTime createdAt;
  final WholesaleQuote? quote;
}

/// A wholesale inquiry: a thread between a buyer and a designer.
class Inquiry {
  const Inquiry({
    required this.id,
    required this.subject,
    required this.open,
    required this.asDesigner,
    required this.buyerId,
    required this.buyerName,
    required this.storeName,
    required this.designerName,
    required this.lastMessage,
    required this.lastMessageAt,
    this.buyerVerified = false,
    this.messages = const <InquiryMessage>[],
  });

  factory Inquiry.fromJson(Map<String, dynamic> json) {
    final buyer = json['buyer'] as Map<String, dynamic>? ?? const {};
    final designer = json['designer'] as Map<String, dynamic>? ?? const {};
    return Inquiry(
      id: json['id'] as String,
      subject: json['subject'] as String? ?? '',
      open: json['state'] != 'closed',
      asDesigner: json['as'] == 'designer',
      buyerId: buyer['id'] as String? ?? '',
      buyerName: buyer['display_name'] as String? ?? '',
      storeName: json['store_name'] as String? ?? '',
      designerName: designer['display_name'] as String? ?? '',
      buyerVerified: json['buyer_status'] == 'verified',
      lastMessage: json['last_message'] as String? ?? '',
      lastMessageAt: DateTime.parse(json['last_message_at'] as String),
      messages: <InquiryMessage>[
        for (final m in json['messages'] as List<dynamic>? ?? const [])
          if (m is Map<String, dynamic>) InquiryMessage.fromJson(m),
      ],
    );
  }

  final String id;
  final String subject;
  final bool open;
  final bool asDesigner;
  final String buyerId;
  final String buyerName;
  final String storeName;
  final String designerName;
  final bool buyerVerified;
  final String lastMessage;
  final DateTime lastMessageAt;
  final List<InquiryMessage> messages;
}

/// Where a wholesale order stands.
enum OrderState {
  requested,
  accepted,
  declined,
  cancelled,
  fulfilled;

  static OrderState parse(Object? value) => OrderState.values.firstWhere(
    (s) => s.name == value,
    orElse: () => OrderState.requested,
  );
}

/// One size of one look in an order.
class OrderLine {
  const OrderLine({
    required this.id,
    required this.postId,
    required this.sizeLabel,
    required this.quantity,
    required this.unitPriceMinor,
    this.caption = '',
    this.imageUrl,
    this.acceptedUnitPriceMinor,
  });

  factory OrderLine.fromJson(Map<String, dynamic> json) => OrderLine(
    id: json['id'] as String? ?? '',
    postId: json['post_id'] as String? ?? '',
    caption: json['caption'] as String? ?? '',
    imageUrl: json['image_url'] as String?,
    sizeLabel: json['size_label'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 0,
    unitPriceMinor: (json['unit_price_minor'] as num?)?.toInt() ?? 0,
    acceptedUnitPriceMinor: (json['accepted_unit_price_minor'] as num?)
        ?.toInt(),
  );

  final String id;
  final String postId;
  final String caption;
  final String? imageUrl;
  final String sizeLabel;
  final int quantity;
  final int unitPriceMinor;

  /// The price the designer confirmed or changed; null until accepted.
  final int? acceptedUnitPriceMinor;

  /// The price the line is worth: the accepted one when set.
  int get priceMinor => acceptedUnitPriceMinor ?? unitPriceMinor;

  int get totalMinor => priceMinor * quantity;
}

/// A bulk or multi-size order from a buyer to a designer.
class WholesaleOrder {
  const WholesaleOrder({
    required this.id,
    required this.state,
    required this.asDesigner,
    required this.buyer,
    required this.designer,
    required this.currency,
    required this.totalUnits,
    required this.totalMinor,
    required this.lines,
    required this.createdAt,
    this.storeName = '',
    this.inquiryId,
    this.note = '',
    this.decisionNote = '',
    this.leadTimeDays,
    this.decidedAt,
    this.fulfilledAt,
    this.cancelledAt,
  });

  factory WholesaleOrder.fromJson(Map<String, dynamic> json) => WholesaleOrder(
    id: json['id'] as String,
    state: OrderState.parse(json['state']),
    asDesigner: json['as'] == 'designer',
    buyer: AccountRef.fromJson(mapOf(json['buyer'])),
    designer: AccountRef.fromJson(mapOf(json['designer'])),
    storeName: json['store_name'] as String? ?? '',
    inquiryId: json['inquiry_id'] as String?,
    currency: json['currency'] as String? ?? '',
    note: json['note'] as String? ?? '',
    decisionNote: json['decision_note'] as String? ?? '',
    leadTimeDays: (json['lead_time_days'] as num?)?.toInt(),
    totalUnits: (json['total_units'] as num?)?.toInt() ?? 0,
    totalMinor: (json['total_minor'] as num?)?.toInt() ?? 0,
    lines: <OrderLine>[
      for (final line in listOf(json['lines'])) OrderLine.fromJson(line),
    ],
    createdAt:
        DateTime.tryParse(json['created_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    decidedAt: DateTime.tryParse(json['decided_at'] as String? ?? ''),
    fulfilledAt: DateTime.tryParse(json['fulfilled_at'] as String? ?? ''),
    cancelledAt: DateTime.tryParse(json['cancelled_at'] as String? ?? ''),
  );

  final String id;
  final OrderState state;

  /// The signed-in account is the designer of this order, not the buyer.
  final bool asDesigner;
  final AccountRef buyer;
  final AccountRef designer;
  final String storeName;
  final String? inquiryId;
  final String currency;
  final String note;
  final String decisionNote;
  final int? leadTimeDays;
  final int totalUnits;
  final int totalMinor;
  final List<OrderLine> lines;
  final DateTime createdAt;
  final DateTime? decidedAt;
  final DateTime? fulfilledAt;
  final DateTime? cancelledAt;

  /// Who the other side is, for the signed-in account.
  String get counterpartName => asDesigner
      ? (storeName.isEmpty ? buyer.displayName : storeName)
      : designer.displayName;
}

/// One size and quantity of a look the buyer is ordering.
class OrderDraftLine {
  const OrderDraftLine({
    required this.postId,
    required this.sizeLabel,
    required this.quantity,
  });

  final String postId;
  final String sizeLabel;
  final int quantity;

  Map<String, Object?> toJson() => <String, Object?>{
    'post_id': postId,
    'size_label': sizeLabel,
    'quantity': quantity,
  };
}

/// A 422 `below_minimum`: a look under its own minimum (when [postId] is
/// set) or the order under the designer's minimum order.
class BelowMinimumFailure extends ApiFailure {
  BelowMinimumFailure(
    super.message, {
    this.postId,
    this.minUnits,
    this.minOrderUnits,
    this.minOrderMinor,
    this.totalUnits,
    this.totalMinor,
  }) : super(status: 422, code: 'below_minimum');

  factory BelowMinimumFailure.fromDetails(
    String message,
    Map<String, dynamic> details,
  ) => BelowMinimumFailure(
    message,
    postId: details['post_id'] as String?,
    minUnits: (details['min_units'] as num?)?.toInt(),
    minOrderUnits: (details['min_order_units'] as num?)?.toInt(),
    minOrderMinor: (details['min_order_minor'] as num?)?.toInt(),
    totalUnits: (details['total_units'] as num?)?.toInt(),
    totalMinor: (details['total_minor'] as num?)?.toInt(),
  );

  final String? postId;
  final int? minUnits;
  final int? minOrderUnits;
  final int? minOrderMinor;
  final int? totalUnits;
  final int? totalMinor;
}

/// Where a sample request stands.
enum SampleState {
  requested,
  approved,
  shipped,
  declined;

  static SampleState parse(Object? value) => SampleState.values.firstWhere(
    (s) => s.name == value,
    orElse: () => SampleState.requested,
  );
}

/// A buyer's request for one look in one size to try before ordering.
class SampleRequest {
  const SampleRequest({
    required this.id,
    required this.state,
    required this.asDesigner,
    required this.buyer,
    required this.designer,
    required this.postId,
    required this.sizeLabel,
    required this.createdAt,
    this.storeName = '',
    this.caption = '',
    this.imageUrl,
    this.note = '',
    this.decisionNote = '',
    this.decidedAt,
    this.shippedAt,
  });

  factory SampleRequest.fromJson(Map<String, dynamic> json) => SampleRequest(
    id: json['id'] as String,
    state: SampleState.parse(json['state']),
    asDesigner: json['as'] == 'designer',
    buyer: AccountRef.fromJson(mapOf(json['buyer'])),
    designer: AccountRef.fromJson(mapOf(json['designer'])),
    storeName: json['store_name'] as String? ?? '',
    postId: json['post_id'] as String? ?? '',
    caption: json['caption'] as String? ?? '',
    imageUrl: json['image_url'] as String?,
    sizeLabel: json['size_label'] as String? ?? '',
    note: json['note'] as String? ?? '',
    decisionNote: json['decision_note'] as String? ?? '',
    createdAt:
        DateTime.tryParse(json['created_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    decidedAt: DateTime.tryParse(json['decided_at'] as String? ?? ''),
    shippedAt: DateTime.tryParse(json['shipped_at'] as String? ?? ''),
  );

  final String id;
  final SampleState state;
  final bool asDesigner;
  final AccountRef buyer;
  final AccountRef designer;
  final String storeName;
  final String postId;
  final String caption;
  final String? imageUrl;
  final String sizeLabel;
  final String note;
  final String decisionNote;
  final DateTime createdAt;
  final DateTime? decidedAt;
  final DateTime? shippedAt;

  String get counterpartName => asDesigner
      ? (storeName.isEmpty ? buyer.displayName : storeName)
      : designer.displayName;
}

/// The sizes a buyer can order a look in.
const List<String> wholesaleSizes = <String>['XS', 'S', 'M', 'L', 'XL', 'XXL'];
