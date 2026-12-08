// The one kind-to-destination map of the Notifications page (the mobile
// app's notificationRoute): likes and comments open the post, quotes and
// status changes the order, payouts the earnings, follows the follower, and
// a parent or guardian's answer (or an expired link) Parent Approval.
import type { Notification } from "@/models";
import { PARENT_APPROVAL_HREF } from "../settings/settings-nav";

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
  }
}
