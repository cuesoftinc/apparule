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
  | "ad";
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
export type ModerationAction =
  "hide_post" | "hide_story" | "suspend_account" | "dismiss";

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
  /** Audit trail (B7a queue row): what was done, by whom, when. */
  action: ModerationAction | null;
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
  caption: string;
  thumb_url: string | null;
  created_at: string;
  /** 1 to `steps`: Submitted, In Review, Decision, Done. */
  step: number;
  steps: number;
  /** Why it is held, in plain words. */
  reason: string;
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
