"use client";

// ThreadBubble — design.md §8.2b (as built): side sent / received ·
// content text / image / typing (MI-17 three-dot "responding…" pulse) ·
// state sending / sent / failed (send-state axis doesn't apply to typing) ·
// per-bubble timestamp beneath the bubble (B3 frame idiom: "14:05"),
// side-aligned; older-than-today messages carry the date.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import Image from "next/image";
import { Reply } from "@/components/icons";
import { useState } from "react";
import { formatDateTimeUtc, formatTimeUtc, isSameUtcDay } from "@/lib/format";
import {
  PhotoGrid,
  QuoteChip,
  type Quote,
} from "@/components/dashboard/messages/ChatBubble";
import { PhotoLightbox } from "@/components/dashboard/messages/PhotoLightbox";
import { useSwipeToReply } from "./use-swipe-to-reply";
import { SafetyStartingLine } from "./SafetyStartingLine";
import { useT } from "@/i18n/I18nProvider";

export type ThreadBubbleContent = "text" | "image" | "typing";
/** `starting`: the photos wait for the safety check to start. */
export type ThreadBubbleState = "sending" | "starting" | "sent" | "failed";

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
  /** A photo message's pictures in order, drawn as the chat draws them. */
  photos?: { id: string; url: string }[];
  /** The message this one answers, above the bubble. */
  quote?: Quote | null;
  onJumpTo?: (messageId: string) => void;
  /** Reply by swiping the bubble sideways or with the Reply control. */
  onReply?: () => void;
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
  photos,
  quote,
  onJumpTo,
  onReply,
}: ThreadBubbleProps) {
  const t = useT();
  const sent = side === "sent";
  const [viewing, setViewing] = useState<number | null>(null);
  const gallery = photos && photos.length > 0 ? photos : null;
  const replyable =
    Boolean(onReply) && state === "sent" && content !== "typing";
  const swipe = useSwipeToReply({
    enabled: replyable,
    mine: sent,
    onReply: () => onReply?.(),
  });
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
      {quote ? (
        <QuoteChip quote={quote} mine={sent} onJumpTo={onJumpTo} />
      ) : null}
      <div
        {...swipe.bind}
        className={clsx(
          "group relative flex max-w-full items-end gap-1",
          sent && "flex-row-reverse",
          !swipe.dragging &&
            "transition-transform duration-120 ease-standard motion-reduce:transition-none",
        )}
      >
        {replyable ? (
          <span
            aria-hidden
            data-testid="swipe-cue"
            style={{ opacity: swipe.progress }}
            className={clsx(
              "pointer-events-none absolute top-1/2 grid size-7 -translate-y-1/2 place-items-center rounded-pill bg-accent-tint text-accent-pressed",
              sent ? "-end-9" : "-start-9",
            )}
          >
            <Reply size={16} aria-hidden />
          </span>
        ) : null}
        {gallery ? (
          <span
            className={clsx(
              "flex max-w-[75%] flex-col gap-1",
              sent ? "items-end" : "items-start",
              (state === "sending" || state === "starting") && "opacity-60",
            )}
          >
            <PhotoGrid
              photos={gallery}
              mine={sent}
              failed={state === "failed"}
              onOpen={setViewing}
            />
            {text ? (
              <span
                className={clsx(
                  "rounded-2xl px-page py-2.5 text-body",
                  sent ? "bg-accent text-on-accent" : "bg-border text-text",
                )}
              >
                {text}
              </span>
            ) : null}
          </span>
        ) : (
          <div
            className={clsx(
              // Figma Thread Bubble: sent = accent fill, received = hairline
              // fill; sending fades.
              "max-w-[75%] overflow-hidden rounded-2xl text-body",
              content !== "image" && "px-page py-2.5",
              sent ? "bg-accent text-on-accent" : "bg-border text-text",
              content === "image" &&
                (sent ? "border-4 border-accent" : "border-4 border-border"),
              (state === "sending" || state === "starting") &&
                content !== "typing" &&
                "opacity-60",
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
        )}
        {replyable ? (
          <Pressable
            type="button"
            aria-label={t("Reply")}
            onClick={onReply}
            className="grid size-8 shrink-0 cursor-pointer place-items-center rounded-pill text-text-2 opacity-0 transition-opacity duration-120 ease-standard hover:bg-hover focus-visible:opacity-100 group-hover:opacity-100 active:bg-pressed motion-reduce:transition-none [@media(pointer:coarse)]:hidden"
          >
            <Reply size={16} aria-hidden />
          </Pressable>
        ) : null}
      </div>
      {gallery ? (
        <PhotoLightbox
          photos={gallery}
          index={viewing}
          onClose={() => setViewing(null)}
        />
      ) : null}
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
      {state === "starting" ? (
        <SafetyStartingLine className="mt-1 text-micro text-text-2" />
      ) : null}
      {state === "failed" && content !== "typing" ? (
        <Pressable
          type="button"
          onClick={onRetry}
          className="mt-1 text-micro font-semibold text-error"
        >
          {t("Failed — tap to retry")}
        </Pressable>
      ) : null}
    </div>
  );
}
