/// Where a 13 to 17 account's parent or guardian approval stands (`GET
/// /api/v1/me` → `parent_consent`). Until it is approved the account is held:
/// the app shows only its Parent Approval screen.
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
/// the parent's name, send time and expiry.
class ParentConsentStatus {
  const ParentConsentStatus({
    required this.state,
    this.parentEmail,
    this.parentName,
    this.sentAt,
    this.expiresAt,
    this.expired = false,
    this.declinedBy,
  });

  /// Null for a body that does not carry a known state.
  static ParentConsentStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final state = ParentConsentState.fromWire(json['state']);
    if (state == null) return null;
    return ParentConsentStatus(
      state: state,
      parentEmail: json['parent_email'] as String?,
      parentName: json['parent_name'] as String?,
      sentAt: DateTime.tryParse(json['sent_at'] as String? ?? ''),
      expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
      expired: json['expired'] == true,
      declinedBy: json['declined_by'] as String?,
    );
  }

  final ParentConsentState state;
  final String? parentEmail;

  /// The parent or guardian's name, as the teen gave it.
  final String? parentName;
  final DateTime? sentAt;
  final DateTime? expiresAt;

  /// The newest link ran out before anyone answered it.
  final bool expired;

  /// The address of the parent or guardian who declined; once set, a new
  /// link goes only to them.
  final String? declinedBy;

  /// Whether the account still waits for a parent or guardian: held, it
  /// sees only the Parent Approval screen.
  bool get waiting => state != ParentConsentState.approved;
}
