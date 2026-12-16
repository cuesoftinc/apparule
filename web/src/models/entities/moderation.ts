// REPORT entity — data-model.md §6.2 (trust & safety, A-6) and
// flows/trust-safety.md §1.

export type ReportSubjectKind =
  | "post"
  | "comment"
  | "account"
  | "story"
  | "reel"
  | "live"
  | "event"
  | "message"
  | "conversation"
  | "ad"
  | "review";
export type ReportReason =
  | "spam"
  | "inappropriate"
  | "counterfeit"
  | "harassment"
  | "other"
  | "intellectual_property"
  | "scam"
  | "minor_safety"
  | "impersonation"
  | "misleading_ad"
  /** Staff-only: a block files one, so staff hear of it (Apple 1.2). */
  | "blocked";
/** Every action POST /moderation/reports/{id}/action takes (api.md §5). */
export type ModerationAction =
  | "hide_post"
  | "hide_story"
  | "hide_event"
  | "hide_review"
  | "cut_live"
  | "pause_ad"
  | "restrict_messaging"
  | "suspend_account"
  | "remove_message"
  | "remove_member"
  | "dismiss"
  | "approve_upload";

/**
 * What an action names beyond itself: the days of restrict_messaging and, on
 * a conversation report, the member it acts on and the held messages it removes.
 */
export interface ModerationActionInput {
  days?: 7 | 30;
  account?: string;
  message_ids?: string[];
}

/** One held message of a message or conversation report (flows/trust-safety.md §2). */
export interface EvidenceLine {
  id: string;
  sender: string | null;
  kind: string;
  body: string | null;
  reported: boolean;
  created_at: string;
  shared_ref?: { type: string; id: string } | null;
}

export interface Report {
  id: string;
  reporter: { id: string; username: string };
  subject_kind: ReportSubjectKind;
  subject_id: string;
  /** Preview of the reported content for the queue row. */
  subject_preview: {
    text: string;
    thumb_url: string | null;
    /** Author of the reported content ("Reported post by @…"), if known. */
    author_username: string | null;
    author_display_name?: string | null;
    author_city?: string | null;
    /** Moderation actions already taken on the author (0 reads "no earlier actions"). */
    author_prior_actions?: number;
    /** Title of what was reported (a look's name, or the post a comment sits on). */
    subject_title?: string | null;
    price_cents?: number | null;
    currency?: string | null;
    fits_you?: boolean;
  };
  reason: ReportReason;
  detail: string | null;
  status: "open" | "actioned" | "dismissed";
  /** Open reports on the same subject (one queue row per subject). */
  report_count?: number;
  /** The evidence hold as staff read it: a message or conversation report's held lines. */
  preview?: {
    text: string;
    author_username: string | null;
    messages?: EvidenceLine[];
    /** direct or group on a conversation report. */
    conversation_kind?: "direct" | "group";
  } | null;
  evidence_hold_until?: string | null;
  /** Audit trail (B7a queue row): what was done, by whom, when. */
  action: ModerationAction | null;
  action_days?: number | null;
  actioned_by: { id: string; username: string } | null;
  actioned_at: string | null;
  created_at: string;
}

/**
 * A held item as its owner sees it (flows/trust-safety.md §1: "Under review").
 * TEST_MODE read ahead of the contract: the API has no owner read of a held
 * post yet.
 */
export interface ReviewStatus {
  post_id: string;
  /** What is held; absent reads as a post. */
  kind?: "post" | "story";
  caption: string;
  thumb_url: string | null;
  created_at: string;
  /** 1 to `steps`: Submitted, In Review, Decision, Done. */
  step: number;
  steps: number;
  /** Why it is held, in plain words; empty when the API gives none. */
  reason: string;
}

/** One row of GET /api/v1/me/under-review: the caller's own item held for a check. */
export interface UnderReviewItem {
  id: string;
  kind: "post" | "story";
  title: string;
  posted_at: string;
  thumb_url: string | null;
  step: number;
  steps: number;
}

/** One row of GET /api/v1/blocks: an account the caller blocked, newest first. */
export interface BlockedAccount {
  account: {
    id: string;
    username: string;
    display_name: string;
    avatar_url: string | null;
    is_designer?: boolean;
    verified?: boolean;
  };
  blocked_at: string;
}

/** A designer whose posts are paused after three escrow-timeout strikes (GET /moderation/paused-designers). */
export interface PausedDesigner {
  username: string;
  display_name: string;
  paused_at: string;
  strikes: number;
}

/** An order under dispute as support reads it (GET /moderation/disputes). */
export interface StaffDispute {
  order_id: string;
  order_number: string;
  customer: string;
  designer: string;
  /** Who opened it: customer, designer or system. */
  disputed_by: string;
  reason: string;
  detail: string | null;
  currency: string;
  /** The held payment, in minor units. */
  amount_cents: number;
  fee_cents: number;
  payment_state: string;
  /** A card dispute with the provider: open, won or lost. */
  chargeback?: "open" | "won" | "lost";
  opened_at: string;
  post_caption: string;
  post_thumb_url: string | null;
  /** disputed: support can settle it; any other status is a card dispute alone. */
  order_status?: string;
}

/** How support settles a dispute: pay the designer, refund in full, or split. */
export type DisputeOutcome = "delivered" | "refunded" | "partial_refund";

/** A money decision that needs a human (GET /moderation/money). */
export interface StaffMoneyOutcome {
  id: string;
  kind: string;
  /** refund_needed, not_applied or transfer_pending when the outcome says what is owed. */
  attention: string | null;
  reason: string | null;
  order_id: string | null;
  order_number: string | null;
  campaign_id: string | null;
  /** The amount it names, else the order's held payment, in minor units. */
  amount_cents: number | null;
  currency: string | null;
  created_at: string;
  resolved_at: string | null;
  resolved_note: string | null;
  /** A failed payout of a delivered order: staff may resend it (POST /moderation/money/{id}/resend-payout). */
  can_resend: boolean;
  /** A failed payout that may have gone out (a timeout, a provider error): look at the provider first; no resend. */
  check_provider_first: boolean;
}
