// The "slow down" line a 429 on a message, a report or an export shows: the
// API's limit (api/common, engineering.md §3) said no, and the caller is told
// to come back later instead of seeing a generic failure.
import { ApiError } from "@/lib/api";
import { tNow } from "@/i18n/marker";

export type SlowDownCall = "messages" | "reports" | "exports";

/** The line for a 429, or null when the error is anything else. */
export function slowDownMessage(
  error: unknown,
  call: SlowDownCall,
): string | null {
  if (!(error instanceof ApiError) || error.status !== 429) return null;
  switch (call) {
    case "messages":
      return tNow(
        "You’re sending messages too fast. Wait a moment and try again.",
      );
    case "reports":
      return tNow("You’ve sent a lot of reports. Try again in a little while.");
    case "exports":
      return tNow(
        "You’ve exported a lot of sessions today. Try again tomorrow.",
      );
  }
}
