// Realtime repository — api.md §2.5: the single-use ticket for the socket.
import { apiFetch } from "@/lib/api";

export interface SocketTicket {
  url: string;
  ticket: string;
  expires_at: string;
}

export const realtimeRepo = {
  /** POST /v1/realtime/ticket — `503 realtime_unavailable` while there is no gateway. */
  ticket: () =>
    apiFetch<SocketTicket>("/v1/realtime/ticket", { method: "POST" }),
};
