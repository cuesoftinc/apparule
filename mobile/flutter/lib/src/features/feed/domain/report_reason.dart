/// SOC-009 report-reason enum (web `ReportReason` parity) plus the D81
/// reasons for the social subjects (story, Reel, live, event, message,
/// conversation, account, ad).
enum ReportReason {
  spam,
  inappropriate,
  counterfeit,
  harassment,
  other,
  minorSafety,
  scam,
  impersonation,
  misleadingAd,
  intellectualProperty;

  /// The five reasons the post report sheet lists today.
  static const List<ReportReason> postReasons = <ReportReason>[
    spam,
    inappropriate,
    counterfeit,
    harassment,
    other,
  ];

  /// The wire name, `minor_safety`.
  String get wireName => switch (this) {
    minorSafety => 'minor_safety',
    misleadingAd => 'misleading_ad',
    intellectualProperty => 'intellectual_property',
    _ => name,
  };
}
