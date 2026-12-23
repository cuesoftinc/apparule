import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:go_router/go_router.dart';

/// THE `NotificationKind → destination` mapping (the interaction audit's
/// CLASS 7 lock): one EXHAUSTIVE switch — no kind can silently ride a
/// grouping getter the way `payout` rode `isOrderKind` into OrderDetail
/// (D21). The exhaustive unit test pins every kind to a route type;
/// adding a kind fails compilation here first.
GoRouteData notificationRoute(
  AppNotification notification,
) => switch (notification.kind) {
  // Order kinds deep-link into the C8 detail the payload names.
  NotificationKind.quote || NotificationKind.statusChange => OrderDetailRoute(
    id: notification.payloadRef,
  ),
  // Payouts land on C14 earnings — never OrderDetail (D21).
  NotificationKind.payout => const EarningsRoute(),
  // Payouts turning on opens the payout screen, where the status reads Active.
  NotificationKind.payoutReady => const PayoutAccountRoute(),
  // Social kinds: the follower's C9 profile / the post's C4 detail.
  NotificationKind.follow => PublicProfileRoute(
    username: notification.actorUsername,
  ),
  NotificationKind.comment ||
  NotificationKind.like => PostDetailRoute(id: notification.payloadRef),
  // Messages open the chat the payload names.
  NotificationKind.storyReply ||
  NotificationKind.message ||
  NotificationKind.messageRequest => ChatRoute(id: notification.payloadRef),
  NotificationKind.eventReminder => EventRoute(id: notification.payloadRef),
  NotificationKind.liveStarted => LiveViewerRoute(id: notification.payloadRef),
  // Ad kinds open the campaign the payload names; Campaign Detail shows
  // Campaign Review while the campaign is still at review.
  NotificationKind.adReview ||
  NotificationKind.adBudgetUsed ||
  NotificationKind.adEnded => AdsCampaignRoute(id: notification.payloadRef),
  // A report decision opens Help and Support: the rules it was read
  // against and where to follow up.
  NotificationKind.reportUpdate => const HelpSupportRoute(),
  // A wholesale order, or the answer to it, opens the order; a sample request,
  // or the answer to it, opens the request.
  NotificationKind.wholesaleOrder || NotificationKind.wholesaleOrderDecision =>
    WholesaleOrderRoute(id: notification.payloadRef),
  NotificationKind.sampleRequest || NotificationKind.sampleDecision =>
    SampleRequestRoute(id: notification.payloadRef),
  // A designer's request or stop opens Measurement Sharing (R5).
  NotificationKind.measurementShareRequest ||
  NotificationKind.measurementShareRevoked => const MeasurementSharingRoute(),
  // A shop customer's answer to a consent link opens that client.
  NotificationKind.clientConsent => ClientRoute(id: notification.payloadRef),
  // The parent's answer, or an expired link, opens Parent Approval.
  NotificationKind.parentConsentApproved ||
  NotificationKind.parentConsentDeclined ||
  NotificationKind.parentConsentExpired => const ParentApprovalRoute(),
  // A 3D try-on made after the shopper left opens Try On for the post.
  NotificationKind.tryOnReady => TryOnRoute(postId: notification.payloadRef),
};
