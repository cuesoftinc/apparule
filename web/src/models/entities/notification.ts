// NOTIFICATION entity — data-model.md §6.4 (90d retention; unread badge
// derives from read_at IS NULL) + NotificationRow kinds (design.md §8.2b).

export type NotificationKind =
  | "like"
  | "follow"
  | "comment"
  | "quote"
  | "status_change"
  | "payout"
  // Stripe turned the designer's payouts on.
  | "payout_ready"
  // A parent or guardian approved or declined the account, or the link expired.
  | "parent_consent_approved"
  | "parent_consent_declined"
  | "parent_consent_expired"
  // A designer asked to read the account's measurements, or stopped (R5).
  | "measurement_share_request"
  | "measurement_share_revoked"
  // A shop customer answered the designer's consent link (payload the client entry id).
  | "client_consent"
  // What staff decided on a report the account filed (flows/trust-safety.md §1).
  | "report_update"
  // A cloud instance request changed status (payload the request id).
  | "instance_request"
  // A wholesale order or sample request came in, or the designer answered it
  // (payload the order or request id).
  | "wholesale_order"
  | "wholesale_order_decision"
  | "sample_request"
  | "sample_decision"
  // A 3D try-on the account left while it was made is ready (payload the post id).
  | "try_on_ready"
  // The Apparule terms change: text is the first sentence, params.body the rest.
  | "terms_update";

/** The parent approval notices: they open Parent Approval and read the account again. */
export const PARENT_CONSENT_NOTICES: readonly NotificationKind[] = [
  "parent_consent_approved",
  "parent_consent_declined",
  "parent_consent_expired",
];

export interface Notification {
  id: string;
  account_id: string;
  kind: NotificationKind;
  /** order/post id the row references. */
  payload_ref: string;
  /** Display line, e.g. "amara.designs quoted your request". */
  text: string;
  /** What a kind carries beside its line (terms_update: body, link, url). */
  params?: Record<string, string>;
  actor: {
    username: string;
    /** The sender's name; absent when the account has only its handle. */
    display_name?: string;
    avatar_url: string | null;
  } | null;
  /** Post thumbnail for like/comment rows (NotificationRow trailing slot). */
  thumb_url: string | null;
  read_at: string | null;
  created_at: string;
}
