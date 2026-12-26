import 'package:freezed_annotation/freezed_annotation.dart';

part 'app_notification.freezed.dart';

/// Notification kinds (SOC-008; web `Notification.kind` parity).
enum NotificationKind {
  quote('quote'),
  comment('comment'),
  like('like'),
  follow('follow'),
  statusChange('status_change'),
  payout('payout'),

  /// Stripe turned a designer's payouts on: the row opens the payout screen.
  payoutReady('payout_ready'),
  storyReply('story_reply'),
  eventReminder('event_reminder'),
  liveStarted('live_started'),
  message('message'),
  messageRequest('message_request'),
  adReview('ad_review'),
  adBudgetUsed('ad_budget_used'),
  adEnded('ad_ended'),
  parentConsentApproved('parent_consent_approved'),
  parentConsentDeclined('parent_consent_declined'),
  parentConsentExpired('parent_consent_expired'),

  /// A designer asked to see the person's measurements, or stopped reading
  /// them: the row opens Measurement Sharing (R5).
  measurementShareRequest('measurement_share_request'),
  measurementShareRevoked('measurement_share_revoked'),

  /// A shop customer answered the consent link a designer sent: the row opens
  /// that client.
  clientConsent('client_consent'),

  /// What staff decided on a report the person filed (Report Sent's "let
  /// you know what we decide").
  reportUpdate('report_update'),

  /// A buyer sent a wholesale order, or the designer decided on it: the row
  /// opens the order.
  wholesaleOrder('wholesale_order'),
  wholesaleOrderDecision('wholesale_order_decision'),

  /// A buyer asked for a sample, or the designer answered: the row opens the
  /// request.
  sampleRequest('sample_request'),
  sampleDecision('sample_decision'),

  /// The 3D try-on the shopper left while it was made is ready: the row opens
  /// Try On for the post.
  tryOnReady('try_on_ready');

  const NotificationKind(this.wireName);

  final String wireName;

  static NotificationKind fromWireName(String name) =>
      values.firstWhere((kind) => kind.wireName == name);

  /// Order-related kinds badge the Orders tab (MI-16) and deep-link into
  /// C8; social kinds link into the feed surfaces.
  bool get isOrderKind => switch (this) {
    NotificationKind.quote ||
    NotificationKind.statusChange ||
    NotificationKind.payout => true,
    NotificationKind.comment ||
    NotificationKind.like ||
    NotificationKind.follow ||
    NotificationKind.storyReply ||
    NotificationKind.eventReminder ||
    NotificationKind.liveStarted ||
    NotificationKind.message ||
    NotificationKind.messageRequest ||
    NotificationKind.adReview ||
    NotificationKind.adBudgetUsed ||
    NotificationKind.adEnded ||
    NotificationKind.payoutReady ||
    NotificationKind.parentConsentApproved ||
    NotificationKind.parentConsentDeclined ||
    NotificationKind.parentConsentExpired ||
    NotificationKind.measurementShareRequest ||
    NotificationKind.measurementShareRevoked ||
    NotificationKind.clientConsent ||
    NotificationKind.reportUpdate ||
    NotificationKind.wholesaleOrder ||
    NotificationKind.wholesaleOrderDecision ||
    NotificationKind.sampleRequest ||
    NotificationKind.sampleDecision ||
    NotificationKind.tryOnReady => false,
  };

  /// A parent or guardian approved or declined the account, or the link
  /// expired: the row opens Parent Approval and the approval is read again.
  bool get isParentConsentKind => switch (this) {
    NotificationKind.parentConsentApproved ||
    NotificationKind.parentConsentDeclined ||
    NotificationKind.parentConsentExpired => true,
    _ => false,
  };
}

/// One activity-sheet row (pages.md C10; web mock seed parity).
@freezed
abstract class AppNotification with _$AppNotification {
  const factory AppNotification({
    required String id,
    required NotificationKind kind,

    /// The order/post id the row deep-links to.
    required String payloadRef,
    required String text,
    required String actorUsername,
    required DateTime createdAt,
    String? actorAvatarUrl,

    /// The sender's name as a reader sees it; `null` with only a handle.
    String? actorDisplayName,
    String? thumbUrl,

    /// `null` = unread (tinted row + dot).
    DateTime? readAt,

    /// What the row is laid out from without reading [text], which the
    /// server writes in the account's language: an event reminder's `event`
    /// title and the `when` it starts (`today` or `tomorrow`).
    @Default(<String, String>{}) Map<String, String> params,
  }) = _AppNotification;

  const AppNotification._();

  bool get unread => readAt == null;

  /// What the row names as the sender: the display name, else the handle.
  String get actorLabel {
    final name = actorDisplayName?.trim();
    return name == null || name.isEmpty ? actorUsername : name;
  }
}
