// The one kind-to-destination map of the Notifications page (the mobile
// app's notificationRoute): likes and comments open the post, quotes and
// status changes the order, payouts the earnings, follows the follower, a
// parent or guardian's answer (or an expired link) Parent Approval, and a
// report decision the support page (the rules it was read against and where
// to follow up).
import type { Notification } from "@/models";
import { PARENT_APPROVAL_HREF, SUPPORT_HREF } from "../settings/settings-nav";

/** The post a row opens, or null for order, payout and follow rows. */
export function postOf(n: Notification): string | null {
  switch (n.kind) {
    case "like":
    case "comment":
      return n.payload_ref;
    case "quote":
    case "status_change":
    case "payout":
    case "follow":
    case "parent_consent_approved":
    case "parent_consent_declined":
    case "parent_consent_expired":
    case "measurement_share_request":
    case "measurement_share_revoked":
    case "report_update":
      return null;
  }
}

/** Where a row that opens no post goes. */
export function routeOf(n: Notification): string {
  switch (n.kind) {
    case "quote":
    case "status_change":
      return `/dashboard/orders/${n.payload_ref}`;
    case "payout":
      return "/dashboard/earnings";
    case "follow":
      return n.actor ? `/dashboard/${n.actor.username}` : "/dashboard";
    case "like":
    case "comment":
      return `/p/${n.payload_ref}`;
    case "parent_consent_approved":
    case "parent_consent_declined":
    case "parent_consent_expired":
      return PARENT_APPROVAL_HREF;
    case "measurement_share_request":
    case "measurement_share_revoked":
      return "/dashboard/settings/measurement-sharing";
    case "report_update":
      return SUPPORT_HREF;
  }
}
