// Why a picture was refused with a 429 and when it can be asked for again:
// the API names the limit (details.reason), its size and the moment it lifts
// (details.reset_at); a 429 without them has only the Retry-After wait.
import type { ApiError } from "@/lib/api";
import { pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";

export type RenderLimitReason =
  "render_day_limit" | "render_post_hour_limit" | "render_portrait_hour_limit";

export interface RenderLimit {
  /** Null when the API did not say which limit it was. */
  reason: RenderLimitReason | null;
  /** The size of the limit, when named. */
  max: number | null;
  /** When asking works again, when the API said. */
  resetAt: Date | null;
}

const REASONS: readonly string[] = [
  "render_day_limit",
  "render_post_hour_limit",
  "render_portrait_hour_limit",
];

export function limitOfRefusal(
  error: ApiError,
  now: () => number = Date.now,
): RenderLimit {
  const d = error.details ?? {};
  const reason =
    typeof d.reason === "string" && REASONS.includes(d.reason)
      ? (d.reason as RenderLimitReason)
      : null;
  const max =
    typeof d.limit === "number" && Number.isFinite(d.limit) ? d.limit : null;
  let resetAt: Date | null = null;
  if (typeof d.reset_at === "string") {
    const at = new Date(d.reset_at);
    if (!Number.isNaN(at.getTime())) resetAt = at;
  }
  if (!resetAt && error.retryAfter !== undefined && error.retryAfter > 0) {
    resetAt = new Date(now() + error.retryAfter * 1000);
  }
  return { reason, max, resetAt };
}

/** The reset moment in the page's language: a clock time today, with the weekday when it is another day. */
export function resetTimeText(at: Date, now: Date = new Date()): string {
  const sameDay = at.toDateString() === now.toDateString();
  return new Intl.DateTimeFormat(pickLocale("en-GB"), {
    ...(sameDay ? {} : { weekday: "short" }),
    hour: "numeric",
    minute: "2-digit",
  }).format(at);
}

/** True when waiting a few minutes will not help: the 24-hour cap. */
export const isDayLimit = (limit: RenderLimit | undefined) =>
  limit?.reason === "render_day_limit";

/** What the notice says: the real reason and the reset time; the short-retry line when nothing is known. */
export function limitNoticeCopy(
  limit: RenderLimit | undefined,
  now: Date = new Date(),
): string {
  if (limit?.reason === "render_day_limit" && limit.resetAt) {
    const time = resetTimeText(limit.resetAt, now);
    return limit.max !== null
      ? tNow(
          "You’ve used all {max} of today’s Try On pictures. You can make more from {time}.",
          { max: limit.max, time },
        )
      : tNow(
          "You’ve used all of today’s Try On pictures. You can make more from {time}.",
          { time },
        );
  }
  if (limit?.reason && limit.reason !== "render_day_limit" && limit.resetAt) {
    return tNow("You’ve asked for a lot of pictures. Try again from {time}.", {
      time: resetTimeText(limit.resetAt, now),
    });
  }
  return tNow("Try again in a few minutes.");
}
