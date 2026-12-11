import 'package:freezed_annotation/freezed_annotation.dart';

part 'shipping.freezed.dart';

/// Where a parcel is collected or delivered (R48; web `ShippingAddress`).
@freezed
abstract class ShippingAddress with _$ShippingAddress {
  const factory ShippingAddress({
    required String name,
    required String phone,
    required String line1,
    required String city,
    required String state,
    required String postalCode,
    required String country,
    String? line2,
    // A pickup address also carries what the customs forms print.
    String? email,
    String? company,
    String? taxId,
  }) = _ShippingAddress;
}

/// The parcel an order packs into: an estimate from the garment until the
/// designer weighs the real piece.
@freezed
abstract class ShippingParcel with _$ShippingParcel {
  const factory ShippingParcel({
    required String garmentType,
    required int weightG,
    required int lengthCm,
    required int widthCm,
    required int heightCm,
  }) = _ShippingParcel;
}

/// One line of the customs declaration.
@freezed
abstract class CustomsItem with _$CustomsItem {
  const factory CustomsItem({
    required String description,
    required String hsCode,
    required String originCountry,
    required int quantity,
    required int declaredCents,
  }) = _CustomsItem;
}

/// A live carrier rate in the order's currency; it holds for 24 hours.
@freezed
abstract class ShippingRate with _$ShippingRate {
  const factory ShippingRate({
    required String id,
    required String carrier,
    required String service,
    // The carrier's rate exactly: no margin is added (R57).
    required int amountCents,
    // The carrier's price to insure the parcel at [insuredCents] (R58).
    required int insuranceCents,
    required int insuredCents,
    required String currency,
    required int etaMinDays,
    required int etaMaxDays,
    required bool dutiesIncluded,
    required DateTime expiresAt,
  }) = _ShippingRate;
}

/// Where a parcel is, in the carrier's words mapped onto ours.
enum ShipmentStatus {
  quoted('quoted'),
  selected('selected'),
  labelCreated('label_created'),
  inTransit('in_transit'),
  outForDelivery('out_for_delivery'),
  delivered('delivered'),
  exception('exception'),
  returned('returned');

  const ShipmentStatus(this.wireName);

  final String wireName;

  static ShipmentStatus fromWireName(String name) =>
      values.firstWhere((status) => status.wireName == name);
}

/// One step the carrier reported.
@freezed
abstract class TrackingEvent with _$TrackingEvent {
  const factory TrackingEvent({
    required String key,
    required ShipmentStatus status,
    required String description,
    required String location,
    required DateTime occurredAt,
  }) = _TrackingEvent;
}

/// Who pays import duties and taxes.
enum DutiesPayer {
  none('none'),
  buyerAtDelivery('buyer_at_delivery'),
  included('included');

  const DutiesPayer(this.wireName);

  final String wireName;

  static DutiesPayer fromWireName(String name) =>
      values.firstWhere((payer) => payer.wireName == name);
}

/// An order's cross-border shipping: rates, customs, label and tracking.
@freezed
abstract class OrderShipping with _$OrderShipping {
  const factory OrderShipping({
    required bool international,
    required String currency,
    required List<ShippingRate> rates,
    required DutiesPayer dutiesPayer,
    required String dutiesNote,
    required ShipmentStatus status,
    required List<TrackingEvent> events,
    required List<CustomsItem> customs,
    ShippingRate? selected,
    ShippingParcel? parcel,
    String? carrier,
    String? trackingNumber,
    // The carrier's public tracking page; both sides get it once a label exists.
    String? trackingUrl,
    // The designer's documents: never sent to the shopper.
    String? labelUrl,
    String? labelFormat,
    String? invoiceUrl,
  }) = _OrderShipping;
}

/// A garment type the API knows: the HS code of each fibre and the parcel a
/// finished piece packs into. The designer's pickers are made from these.
class ShippingGarment {
  const ShippingGarment({
    required this.type,
    required this.label,
    required this.hsCotton,
    required this.hsSynthetic,
    required this.hsOther,
    required this.weightG,
    required this.lengthCm,
    required this.widthCm,
    required this.heightCm,
  });

  final String type;
  final String label;
  final String hsCotton;
  final String hsSynthetic;
  final String hsOther;
  final int weightG;
  final int lengthCm;
  final int widthCm;
  final int heightCm;
}

/// Every HS code the garments map, each once, with the garments and fibres it
/// is for: the code picker's options, sorted by code.
List<({String code, String label})> hsCodeOptions(
  List<ShippingGarment> garments,
) {
  final labels = <String, String>{};
  for (final g in garments) {
    for (final (code, fibre) in <(String, String)>[
      (g.hsCotton, 'cotton'),
      (g.hsSynthetic, 'man-made fibre'),
      (g.hsOther, 'other fibre'),
    ]) {
      final label = '${g.label}, $fibre';
      labels[code] = labels.containsKey(code)
          ? '${labels[code]} · $label'
          : label;
    }
  }
  return <({String code, String label})>[
    for (final code in (labels.keys.toList()..sort()))
      (code: code, label: labels[code]!),
  ];
}

extension ShippingRateTotal on ShippingRate {
  /// What the shopper pays the carrier through us: transport and insurance.
  int get totalCents => amountCents + insuranceCents;
}
