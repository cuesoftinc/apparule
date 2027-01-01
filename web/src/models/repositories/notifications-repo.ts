// Notifications repository — api.md §5 (GET /notifications, POST /notifications/read, DELETE /notifications/{id}).
import { apiFetch, type Page } from "@/lib/api";
import type { Notification } from "../entities/notification";
import { HANDLES_HEADER } from "./portrait-repo";

export const notificationsRepo = {
  /** GET /api/v1/notifications — activity list (90d retention). */
  list: (cursor?: string) =>
    apiFetch<Page<Notification>>(
      `/v1/notifications${cursor ? `?cursor=${cursor}` : ""}`,
      { headers: { [HANDLES_HEADER]: "terms_update" } },
    ),

  /** POST /api/v1/notifications/read — clears badges (MI-16). */
  markRead: (ids?: string[]) =>
    apiFetch<void>("/v1/notifications/read", {
      method: "POST",
      json: ids ? { ids } : {},
    }),

  /** DELETE /api/v1/notifications/{id} — dismisses one of the caller's rows. */
  dismiss: (id: string) =>
    apiFetch<void>(`/v1/notifications/${encodeURIComponent(id)}`, {
      method: "DELETE",
    }),
};
