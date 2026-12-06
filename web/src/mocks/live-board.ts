// Mock of GET /api/v1/live (api.md §2.9): one stream on air, one scheduled
// and one replay, built from the Reels seed so hosts and covers are real.
import type { LiveBoard } from "@/models";
import { getReelsStore } from "./reels-store";

const HOUR_MS = 3_600_000;

export function liveBoard(now: Date = new Date()): LiveBoard {
  const reels = getReelsStore().list("reels", null, 10).items;
  const [first, second, third] = reels;
  const start = new Date(now);
  start.setDate(start.getDate() + 3);
  start.setHours(19, 0, 0, 0);
  return {
    now: first
      ? [
          {
            id: "live-ankara-fittings",
            host: first.designer,
            title: "Ankara Fittings Live",
            status: "live",
            cover_url: first.playback.poster_url ?? null,
            started_at: new Date(now.getTime() - HOUR_MS).toISOString(),
            viewers: 1200,
            followed: true,
          },
        ]
      : [],
    upcoming: second
      ? [
          {
            id: "live-lagos-runway",
            host: second.designer,
            title: "Lagos Runway Preview",
            status: "scheduled",
            cover_url: second.playback.poster_url ?? null,
            scheduled_at: start.toISOString(),
            viewers: 0,
          },
        ]
      : [],
    replays: third
      ? [
          {
            ...third,
            kind: "replay",
            caption: "Studio Walkthrough",
            view_count: 3400,
          },
        ]
      : [],
    next_cursor: null,
  };
}
