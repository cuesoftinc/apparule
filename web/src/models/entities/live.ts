// Live and events board — api.md §2.9 `GET /live` (the Discover Runways and
// Events section, C43): streams on air, scheduled streams, and replays.
import type { AccountRef, Reel } from "./reel";

export type LiveStatus = "scheduled" | "preparing" | "live" | "ended" | "cut";

export interface LiveStream {
  id: string;
  host: AccountRef;
  title: string;
  status: LiveStatus;
  cover_url?: string | null;
  scheduled_at?: string | null;
  started_at?: string | null;
  /** Watching now. */
  viewers?: number;
  /** The caller follows the host. */
  followed?: boolean;
}

export interface LiveBoard {
  now: LiveStream[];
  upcoming: LiveStream[];
  replays: Reel[];
  next_cursor?: string | null;
}
