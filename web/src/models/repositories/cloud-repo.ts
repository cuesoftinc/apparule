// Cloud instance requests — api.md §2.1 (APP-002): the requester's own list and
// request, and the staff queue and status change.
import { apiFetch, type Page } from "@/lib/api";
import type {
  InstanceRequest,
  InstanceRequestStatus,
  InstanceStatusInput,
  StaffInstanceRequest,
} from "../entities/cloud";

export const cloudRepo = {
  /** GET /api/v1/instance-requests — the caller's workspace, newest first. */
  mine: () => apiFetch<Page<InstanceRequest>>("/v1/instance-requests"),

  /** POST /api/v1/instance-requests — consent-gated (`consent_required` until both documents are recorded). */
  request: (notes: string) =>
    apiFetch<InstanceRequest>("/v1/instance-requests", {
      method: "POST",
      json: { notes },
    }),

  /** GET /api/v1/moderation/instance-requests — staff only; open requests first. */
  queue: (status?: InstanceRequestStatus, cursor?: string) => {
    const query = new URLSearchParams();
    if (status) query.set("status", status);
    if (cursor) query.set("cursor", cursor);
    const tail = query.toString();
    return apiFetch<Page<StaffInstanceRequest>>(
      `/v1/moderation/instance-requests${tail ? `?${tail}` : ""}`,
    );
  },

  /** POST /api/v1/moderation/instance-requests/{id}/status — staff only; the requester is notified. */
  setStatus: (id: string, input: InstanceStatusInput) =>
    apiFetch<StaffInstanceRequest>(
      `/v1/moderation/instance-requests/${encodeURIComponent(id)}/status`,
      { method: "POST", json: input },
    ),
};
