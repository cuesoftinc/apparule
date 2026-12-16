// Trust & safety repository — api.md §5 (reports, blocks, moderation queue).
import { apiFetch, type Page } from "@/lib/api";
import type { CommissionRequest, ThreadMessage } from "../entities/order";
import type {
  BlockedAccount,
  ModerationAction,
  ModerationActionInput,
  Report,
  ReportReason,
  ReportSubjectKind,
  ReviewStatus,
  DisputeOutcome,
  StaffDispute,
  StaffMoneyOutcome,
  UnderReviewItem,
} from "../entities/moderation";

export const moderationRepo = {
  /** POST /api/v1/reports */
  fileReport: (
    subjectKind: ReportSubjectKind,
    subjectId: string,
    reason: ReportReason,
    detail?: string,
  ) =>
    apiFetch<Report>("/v1/reports", {
      method: "POST",
      json: {
        subject_kind: subjectKind,
        subject_id: subjectId,
        reason,
        detail,
      },
    }),

  /**
   * POST/DELETE /api/v1/blocks/{account} — silent (data-model §6.2); [from]
   * names the content the block was made from, for the staff signal.
   */
  block: (account: string, from?: { kind: string; id: string } | null) =>
    apiFetch<void>(`/v1/blocks/${account}`, {
      method: "POST",
      ...(from ? { json: { from_kind: from.kind, from_id: from.id } } : {}),
    }),
  unblock: (account: string) =>
    apiFetch<void>(`/v1/blocks/${account}`, { method: "DELETE" }),

  /** GET /api/v1/blocks — the caller's blocked accounts, newest block first. */
  blocked: (cursor?: string) =>
    apiFetch<Page<BlockedAccount>>(
      `/v1/blocks${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),

  /** GET /api/v1/moderation/queue — staff only; open rows first, then the answered ones. */
  queue: (cursor?: string) =>
    apiFetch<Page<Report>>(
      `/v1/moderation/queue${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/moderation/disputes — staff only; the longest waiting first. */
  disputes: (cursor?: string) =>
    apiFetch<Page<StaffDispute>>(
      `/v1/moderation/disputes${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/moderation/money — staff only; money outcomes nobody has resolved. */
  moneyOutcomes: (cursor?: string) =>
    apiFetch<Page<StaffMoneyOutcome>>(
      `/v1/moderation/money${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** POST /api/v1/moderation/money/{id}/resolve — closes it with a note (1 to 500 characters). */
  resolveMoney: (id: string, note: string) =>
    apiFetch<StaffMoneyOutcome>(`/v1/moderation/money/${id}/resolve`, {
      method: "POST",
      json: { note },
    }),

  /**
   * POST /api/v1/moderation/money/{id}/resend-payout — staff only; sends a failed payout again as a new
   * transfer (the failed attempt is reversed in the ledger first). 409 payout_not_failed when it already was.
   */
  resendPayout: (id: string) =>
    apiFetch<{ order_id: string; attempt: number; reference: string }>(
      `/v1/moderation/money/${id}/resend-payout`,
      { method: "POST" },
    ),

  /** GET /api/v1/moderation/requests/{id} — staff only; an order with a dispute, with its snapshot. */
  disputeOrder: (orderId: string) =>
    apiFetch<CommissionRequest>(`/v1/moderation/requests/${orderId}`),

  /** GET /api/v1/moderation/requests/{id}/messages — staff only; the order's thread. */
  disputeMessages: (orderId: string) =>
    apiFetch<Page<ThreadMessage>>(
      `/v1/moderation/requests/${orderId}/messages`,
    ),

  /** POST /api/v1/moderation/requests/{id}/messages — support writes into an open dispute's thread. */
  postDisputeMessage: (orderId: string, body: string) =>
    apiFetch<ThreadMessage>(`/v1/moderation/requests/${orderId}/messages`, {
      method: "POST",
      json: { body },
    }),

  /**
   * POST /api/v1/moderation/requests/{id}/resolve — release the payout to the
   * designer, refund the shopper in full, or refund [refundCents] and release
   * the rest.
   */
  resolveDispute: (
    orderId: string,
    outcome: DisputeOutcome,
    refundCents?: number,
  ) =>
    apiFetch<unknown>(`/v1/moderation/requests/${orderId}/resolve`, {
      method: "POST",
      json:
        outcome === "partial_refund"
          ? { outcome, refund_cents: refundCents }
          : { outcome },
    }),

  /** POST /api/v1/moderation/reports/{id}/action */
  act: (
    reportId: string,
    action: ModerationAction,
    input: ModerationActionInput = {},
  ) =>
    apiFetch<Report>(`/v1/moderation/reports/${reportId}/action`, {
      method: "POST",
      json: { action, ...input },
    }),

  /** POST /api/v1/me/restriction/review — Ask for Review of a messaging restriction. */
  askRestrictionReview: () =>
    apiFetch<void>("/v1/me/restriction/review", { method: "POST" }),

  /** GET /api/v1/me/under-review: the caller's own items held for a check. */
  underReview: () => apiFetch<Page<UnderReviewItem>>("/v1/me/under-review"),

  /** GET /api/v1/me/under-review/{id}: one held item, or not_found for anyone else's. */
  reviewStatus: async (id: string): Promise<ReviewStatus> => {
    const item = await apiFetch<UnderReviewItem>(
      `/v1/me/under-review/${encodeURIComponent(id)}`,
    );
    return {
      post_id: item.id,
      kind: item.kind,
      caption: item.title,
      thumb_url: item.thumb_url,
      created_at: item.posted_at,
      step: item.step,
      steps: item.steps,
      reason: "",
    };
  },
};
