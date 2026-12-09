"use client";

// ThreadBubble — design.md §8.2b (as built): side sent / received ·
// content text / image / typing (MI-17 three-dot "responding…" pulse) ·
// state sending / sent / failed (send-state axis doesn't apply to typing) ·
// per-bubble timestamp beneath the bubble (B3 frame idiom: "14:05"),
// side-aligned; older-than-today messages carry the date.
import clsx from "clsx";
import Image from "next/image";
import { formatDateTimeUtc, formatTimeUtc, isSameUtcDay } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";

export type ThreadBubbleContent = "text" | "image" | "typing";
export type ThreadBubbleState = "sending" | "sent" | "failed";

export interface ThreadBubbleProps {
  side: "sent" | "received";
  content?: ThreadBubbleContent;
  state?: ThreadBubbleState;
  text?: string;
  imageUrl?: string;
  /** ISO send time — renders under the bubble once the message is sent. */
  timestamp?: string | null;
  onRetry?: () => void;
  className?: string;
}

export function ThreadBubble({
  side,
  content = "text",
  state = "sent",
  text,
  imageUrl,
  timestamp,
  onRetry,
  className,
}: ThreadBubbleProps) {
  const t = useT();
  const sent = side === "sent";
  // B3 frame: bare "HH:mm" under each bubble; messages from an earlier day
  // prefix the date (the OrderTimelineRow idiom) so times stay meaningful.
  const showTimestamp = Boolean(
    timestamp && content !== "typing" && state === "sent",
  );
  return (
    <div
      data-side={side}
      data-content={content}
      data-state={content === "typing" ? undefined : state}
      className={clsx(
        "flex w-full flex-col",
        sent ? "items-end" : "items-start",
        className,
      )}
    >
      <div
        className={clsx(
          // Figma Thread Bubble: sent = accent fill, received = hairline
          // fill; sending fades.
          "max-w-[75%] overflow-hidden rounded-2xl text-body",
          content !== "image" && "px-4 py-2.5",
          sent ? "bg-accent text-on-accent" : "bg-border text-text",
          content === "image" &&
            (sent ? "border-4 border-accent" : "border-4 border-border"),
          state === "sending" && content !== "typing" && "opacity-60",
        )}
      >
        {content === "typing" ? (
          <span
            data-testid="typing-dots"
            aria-label={t("responding…")}
            className="flex items-center gap-1 py-1"
          >
            {[0, 1, 2].map((i) => (
              <span
                key={i}
                className="size-1.5 rounded-pill bg-text-2 animate-[typing-pulse_1.2s_ease-in-out_infinite] motion-reduce:animate-none"
                style={{ animationDelay: `${i * 150}ms` }}
              />
            ))}
          </span>
        ) : content === "image" && imageUrl ? (
          <span className="relative block h-48 w-56 max-w-full">
            <Image
              src={imageUrl}
              alt=""
              fill
              sizes="224px"
              className="object-cover"
            />
          </span>
        ) : (
          text
        )}
      </div>
      {showTimestamp ? (
        <time
          dateTime={timestamp!}
          // The label is UTC-derived — a pure function of the instant, so
          // SSR and the client emit the identical string in any timezone.
          // suppressHydrationWarning guards only the same-day check racing
          // a UTC midnight between server render and hydration.
          suppressHydrationWarning
          className="tnum mt-0.5 text-micro text-text-2"
        >
          {isSameUtcDay(timestamp!, new Date())
            ? formatTimeUtc(timestamp!)
            : formatDateTimeUtc(timestamp!)}
        </time>
      ) : null}
      {state === "failed" && content !== "typing" ? (
        <button
          type="button"
          onClick={onRetry}
          className="mt-1 text-micro font-semibold text-error"
        >
          {t("Failed — tap to retry")}
        </button>
      ) : null}
    </div>
  );
}
