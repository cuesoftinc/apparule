// Trust & safety repository — api.md §5 (reports, blocks, moderation queue).
import { apiFetch, type Page } from "@/lib/api";
import type {
  BlockedAccount,
  ModerationAction,
  ModerationActionInput,
  Report,
  ReportReason,
  ReportSubjectKind,
  ReviewStatus,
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

  /** GET /api/v1/posts/{id}/review — the owner of a held post only. */
  reviewStatus: (postId: string) =>
    apiFetch<ReviewStatus>(`/v1/posts/${postId}/review`),
};
