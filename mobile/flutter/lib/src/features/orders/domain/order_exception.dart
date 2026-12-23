/// The C5 submit error surface the UI handles — flows/request.md §1
/// failure-taxonomy parity (web `ApiError.code`); transport/provider
/// details never cross the repository boundary.
enum OrderErrorCode {
  /// An open request already exists for this customer+post (web 409
  /// `duplicate_request`) — the error banner offers "View orders".
  duplicateRequest,

  /// The picked vault session vanished between steps (web 422
  /// `snapshot_invalid`).
  snapshotInvalid,

  /// The checkout could not be started, opened or completed (pay).
  paymentFailed,

  /// No carrier is configured: the order pays without shipping (404
  /// `shipping_unavailable`).
  shippingUnavailable,

  /// The designer has no pickup address yet (409 `ship_from_missing`).
  shipFromMissing,

  /// An address failed its country's rules (422 `address_invalid`); the
  /// failing fields are in [OrderException.fields].
  addressInvalid,

  /// The parcel or a customs line failed its rules (422 `parcel_invalid` or
  /// `customs_invalid`); the failing fields are in [OrderException.fields].
  shippingInvalid,

  /// No carrier ships this parcel on this route, or the carrier could not
  /// be reached.
  shippingFailed,

  /// The carrier did not sell the delivery label (503 `label_unavailable`):
  /// the team has been alerted and the order stays in progress.
  labelUnavailable,

  /// Anything else — the generic "try again" banner.
  networkFailed,
}

/// Repository-boundary order failure carrying a UI-mappable [code]
/// (the `EarningsException` shape, carried to orders).
class OrderException implements Exception {
  const OrderException(
    this.code, [
    this.message,
    this.fields = const <String, String>{},
  ]);

  final OrderErrorCode code;

  /// Field name to what is wrong with it, for [OrderErrorCode.addressInvalid].
  final Map<String, String> fields;

  /// Underlying detail, for logs — never rendered verbatim.
  final String? message;

  @override
  String toString() =>
      'OrderException(${code.name}${message == null ? '' : ': $message'})';
}
