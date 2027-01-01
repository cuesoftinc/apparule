// The one kind-to-destination map of the Notifications page (the mobile
// app's notificationRoute): likes and comments open the post, quotes and
// status changes the order, payouts the earnings, payouts turning on the payout settings, follows the follower, a
// parent or guardian's answer (or an expired link) Parent Approval, and a
// report decision the support page (the rules it was read against and where
// to follow up), a shop customer's consent answer that client's page, a cloud instance request the Cloud page, and a wholesale
// order or sample request its own screen.
import type { Notification } from "@/models";
import { CLOUD_PATH } from "@/lib/cloud";
import { WEB_TRY_ON_ROUTE, tryOnHref } from "@/lib/try-on-link";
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
    case "payout_ready":
    case "follow":
    case "parent_consent_approved":
    case "parent_consent_declined":
    case "parent_consent_expired":
    case "measurement_share_request":
    case "measurement_share_revoked":
    case "client_consent":
    case "report_update":
    case "instance_request":
    case "wholesale_order":
    case "wholesale_order_decision":
    case "sample_request":
    case "sample_decision":
    case "try_on_ready":
    case "terms_update":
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
    case "payout_ready":
      return "/dashboard/settings/payout";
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
    case "client_consent":
      return `/dashboard/studio/clients/${encodeURIComponent(n.payload_ref)}`;
    case "report_update":
      return SUPPORT_HREF;
    case "instance_request":
      return CLOUD_PATH;
    case "wholesale_order":
    case "wholesale_order_decision":
      return `/dashboard/wholesale/orders/${encodeURIComponent(n.payload_ref)}`;
    case "sample_request":
    case "sample_decision":
      return `/dashboard/wholesale/samples/${encodeURIComponent(n.payload_ref)}`;
    case "terms_update":
      return "https://terms.cuesoft.io/apparule/";
    case "try_on_ready":
      // Try On for the post where the web has it, else the post itself.
      return WEB_TRY_ON_ROUTE
        ? tryOnHref(encodeURIComponent(n.payload_ref))
        : `/p/${encodeURIComponent(n.payload_ref)}`;
  }
}
