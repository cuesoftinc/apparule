// Live and events repository — api.md §2.9.
import { apiFetch } from "@/lib/api";
import type { LiveBoard } from "../entities/live";

export const liveRepo = {
  /** GET /api/v1/live — now, upcoming and replays. */
  board: () => apiFetch<LiveBoard>("/v1/live"),
};
