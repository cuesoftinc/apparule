/// Where a 13 to 17 account's parent or guardian approval stands (`GET
/// /api/v1/me` → `parent_consent`). Until it is approved the account can look
/// around but cannot post, message, be measured or order.
enum ParentConsentState {
  pending,
  approved,
  declined;

  static ParentConsentState? fromWire(Object? value) => switch (value) {
    'pending' => ParentConsentState.pending,
    'approved' => ParentConsentState.approved,
    'declined' => ParentConsentState.declined,
    _ => null,
  };
}

/// A 13 to 17 account's approval: the state, and the newest link's address,
/// send time and expiry.
class ParentConsentStatus {
  const ParentConsentStatus({
    required this.state,
    this.parentEmail,
    this.sentAt,
    this.expiresAt,
    this.expired = false,
  });

  /// Null for a body that does not carry a known state.
  static ParentConsentStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final state = ParentConsentState.fromWire(json['state']);
    if (state == null) return null;
    return ParentConsentStatus(
      state: state,
      parentEmail: json['parent_email'] as String?,
      sentAt: DateTime.tryParse(json['sent_at'] as String? ?? ''),
      expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
      expired: json['expired'] == true,
    );
  }

  final ParentConsentState state;
  final String? parentEmail;
  final DateTime? sentAt;
  final DateTime? expiresAt;

  /// The newest link ran out before anyone answered it.
  final bool expired;

  /// Whether the account still waits for a parent or guardian.
  bool get waiting => state != ParentConsentState.approved;
}
