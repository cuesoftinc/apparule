// What a 429 from a sign-in call says: the wait the API asked for (Retry-After), in the page's language.
import { ApiError } from "@/lib/api";
import { tNow } from "@/i18n/marker";

/** Which sign-in call was refused: asking for a code, or trying one. */
export type RateLimitedCall = "request" | "verify";

export function rateLimitedMessage(
  error: ApiError,
  call: RateLimitedCall,
): string {
  const seconds = error.retryAfter;
  if (seconds === undefined || seconds <= 0) {
    return tNow("Too many tries. Wait a little and try again.");
  }
  if (call === "request" && seconds < 60) {
    return tNow(
      "Wait {seconds, plural, =1{1 second} other{{seconds} seconds}} before asking for another code.",
      { seconds },
    );
  }
  const minutes = Math.max(1, Math.ceil(seconds / 60));
  return call === "request"
    ? tNow(
        "Too many codes requested. Try again in {minutes, plural, =1{1 minute} other{{minutes} minutes}}.",
        { minutes },
      )
    : tNow(
        "Too many sign-in attempts. Try again in {minutes, plural, =1{1 minute} other{{minutes} minutes}}.",
        { minutes },
      );
}
