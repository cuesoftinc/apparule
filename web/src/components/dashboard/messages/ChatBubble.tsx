"use client";

// Message Bubble — Figma 278:2027: received bubbles take the hairline fill
// with a 4 px corner at the foot toward the sender, sent bubbles the accent;
// kinds text, story reply, shared look, image, deleted and system; a sent
// bubble carries its delivery line (Sending…, Sent, Not sent. Tap to retry).
// The bubble opens the Message actions from a hover control, a long press or
// the context menu.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import { Ban, CircleAlert, Ellipsis, Reply } from "@/components/icons";
import { useRef, useState } from "react";
import type { ChatMessage } from "@/models";
import type { ChatEntry } from "@/controllers/use-conversation";
import { useSwipeToReply } from "@/components/ui/use-swipe-to-reply";
import { PhotoLightbox } from "./PhotoLightbox";
import { Face } from "./parts";
import { SharedLookCard } from "./SharedLookCard";
import { SAFETY_STARTING_LINE } from "@/models/repositories/upload";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

const LONG_PRESS_MS = 450;

const RECEIVED_SHAPE = "rounded-2xl rounded-es-sm";
const SENT_SHAPE = "rounded-2xl rounded-ee-sm";

export interface ChatBubbleProps {
  entry: ChatEntry;
  /** The reply this message answers, when it is in the loaded thread. */
  replyTo?: ChatMessage;
  reaction?: string;
  onActions: (entry: ChatEntry, anchor: DOMRect) => void;
  /** Reply by swiping the bubble sideways, or with the Reply control. */
  onReply?: (entry: ChatEntry) => void;
  onRetry: (key: string) => void;
  /** A tap on the quote scrolls the thread to the original. */
  onJumpTo?: (messageId: string) => void;
}

export interface Quote {
  id: string;
  author: string | null;
  text: string;
  deleted: boolean;
}

/** The quote a reply carries: the server's copy, else the loaded original. */
function quoteOf(message: ChatMessage, replyTo?: ChatMessage): Quote | null {
  const q = message.reply_to;
  if (q) {
    return {
      id: q.id,
      author: q.sender?.display_name ?? null,
      text: q.preview,
      deleted: q.deleted,
    };
  }
  if (!message.reply_to_id || !replyTo) return null;
  return {
    id: replyTo.id,
    author: replyTo.sender?.display_name ?? null,
    text: replyTo.body ?? (replyTo.kind === "image" ? tNow("Photo") : ""),
    deleted: replyTo.deleted,
  };
}

export function QuoteChip({
  quote,
  mine,
  onJumpTo,
}: {
  quote: Quote;
  mine: boolean;
  onJumpTo?: (id: string) => void;
}) {
  const t = useT();
  return (
    <Pressable
      type="button"
      data-testid="reply-quote"
      aria-label={t("Go to the message you replied to: {text}", {
        text: quote.deleted ? t("Message deleted") : quote.text,
      })}
      onClick={() => onJumpTo?.(quote.id)}
      className={clsx(
        "block max-w-[232px] rounded-card border-s-[3px] bg-raised px-2.5 py-1.5 text-start text-micro transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        "border-accent",
        mine ? "self-end" : "self-start",
      )}
    >
      {quote.author ? (
        <span className="block truncate font-semibold text-text">
          {quote.author}
        </span>
      ) : null}
      <span className="block truncate text-text-2">
        {quote.deleted ? t("Message deleted") : quote.text}
      </span>
    </Pressable>
  );
}

function Body({ entry }: { entry: ChatEntry }) {
  return (
    <span className="block max-w-[232px] whitespace-pre-wrap break-words text-body">
      {entry.message.body}
    </span>
  );
}

/** The photos of an image message: one wide, two side by side, a grid of up to four. */
export function PhotoGrid({
  photos,
  mine,
  failed,
  onOpen,
}: {
  photos: { id: string; url: string }[];
  mine: boolean;
  failed: boolean;
  onOpen: (index: number) => void;
}) {
  const t = useT();
  const shown = photos.slice(0, 4);
  const extra = photos.length - shown.length;
  return (
    <span
      data-testid="photo-grid"
      data-count={photos.length}
      className={clsx(
        "grid w-60 max-w-full gap-0.5 overflow-hidden",
        shown.length === 1 ? "grid-cols-1" : "grid-cols-2",
        mine ? SENT_SHAPE : RECEIVED_SHAPE,
        failed && "outline outline-1 outline-error",
      )}
    >
      {shown.map((photo, i) => (
        <Pressable
          key={photo.id}
          type="button"
          aria-label={t("Open photo {number} of {total}", {
            number: i + 1,
            total: photos.length,
          })}
          onClick={() => onOpen(i)}
          className={clsx(
            "relative block cursor-pointer overflow-hidden bg-border",
            shown.length === 1
              ? "h-72"
              : shown.length === 2
                ? "h-44"
                : "h-[119px]",
            shown.length === 3 && i === 0 && "col-span-2 h-40",
          )}
        >
          {/* eslint-disable-next-line @next/next/no-img-element -- a signed or local preview at its own size */}
          <img
            src={photo.url}
            alt=""
            className="absolute inset-0 size-full object-cover"
          />
          {extra > 0 && i === shown.length - 1 ? (
            <span className="absolute inset-0 grid place-items-center bg-scrim/50 font-display text-body-lg font-bold text-white">
              +{extra}
            </span>
          ) : null}
        </Pressable>
      ))}
    </span>
  );
}

export function ChatBubble({
  entry,
  replyTo,
  reaction,
  onActions,
  onReply,
  onRetry,
  onJumpTo,
}: ChatBubbleProps) {
  const t = useT();
  const { message, mine, state } = entry;
  const press = useRef<ReturnType<typeof setTimeout> | null>(null);
  const holder = useRef<HTMLDivElement | null>(null);
  const side = mine ? "sent" : "received";
  const [viewing, setViewing] = useState<number | null>(null);
  const photos =
    message.attachments && message.attachments.length > 0
      ? message.attachments
      : message.image_url
        ? [{ id: `${message.id}-0`, url: message.image_url }]
        : [];
  const quote = message.deleted ? null : quoteOf(message, replyTo);
  const actionable =
    state !== "failed" && state !== "sending" && state !== "starting";
  const replyable = Boolean(onReply) && actionable && !message.deleted;
  const swipe = useSwipeToReply({
    enabled: replyable,
    mine,
    onReply: () => onReply?.(entry),
  });

  const open = () => {
    const rect = holder.current?.getBoundingClientRect();
    if (rect && actionable) onActions(entry, rect);
  };

  if (message.kind === "system") {
    return (
      <div className="flex justify-center px-page py-1.5">
        <span
          data-testid="system-line"
          className="rounded-pill bg-raised px-3 py-1 text-micro text-text-2"
        >
          {message.body}
        </span>
      </div>
    );
  }

  const shared =
    (message.kind === "shared_post" || message.kind === "shared_reel") &&
    message.shared_ref &&
    !message.deleted
      ? message.shared_ref
      : null;

  let content: React.ReactNode;
  if (message.deleted) {
    content = (
      <span
        data-testid="deleted-message"
        className="flex items-center gap-2 rounded-pill border border-border px-3 py-2 text-caption text-text-2"
      >
        <Ban size={14} aria-hidden />

        {t("This message was deleted")}
      </span>
    );
  } else if (shared) {
    content = <SharedLookCard postId={shared.id} side={side} />;
  } else if (message.kind === "image" && photos.length > 0) {
    content = (
      <span
        className={clsx(
          "flex flex-col gap-1",
          mine ? "items-end" : "items-start",
          (state === "sending" || state === "starting") && "opacity-70",
        )}
      >
        <PhotoGrid
          photos={photos}
          mine={mine}
          failed={state === "failed"}
          onOpen={setViewing}
        />
        {message.body ? (
          <span
            className={clsx(
              "px-3.5 py-2.5",
              mine
                ? `${SENT_SHAPE} bg-accent text-on-accent`
                : `${RECEIVED_SHAPE} bg-border text-text`,
            )}
          >
            <Body entry={entry} />
          </span>
        ) : null}
      </span>
    );
  } else {
    content = (
      <span
        className={clsx(
          "px-3.5 py-2.5",
          mine
            ? `${SENT_SHAPE} bg-accent text-on-accent`
            : `${RECEIVED_SHAPE} bg-border text-text`,
          (state === "sending" || state === "starting") && "opacity-70",
        )}
      >
        <Body entry={entry} />
      </span>
    );
  }

  const storyReply = message.kind === "story_reply" && !message.deleted;
  const story = message.shared_ref;

  return (
    <div
      data-testid="message"
      data-side={side}
      data-kind={message.kind}
      data-state={state}
      className={clsx(
        "group relative flex flex-col gap-1 px-page py-0.5",
        mine ? "items-end" : "items-start",
      )}
    >
      {replyable ? (
        <span
          aria-hidden
          data-testid="swipe-cue"
          style={{ opacity: swipe.progress }}
          className={clsx(
            "pointer-events-none absolute top-1/2 grid size-7 -translate-y-1/2 place-items-center rounded-pill bg-accent-tint text-accent-pressed",
            mine ? "end-4" : "start-4",
          )}
        >
          <Reply size={16} aria-hidden />
        </span>
      ) : null}
      <div
        ref={holder}
        {...swipe.bind}
        onContextMenu={(e) => {
          if (!actionable) return;
          e.preventDefault();
          open();
        }}
        onTouchStart={() => {
          if (!actionable) return;
          press.current = setTimeout(open, LONG_PRESS_MS);
        }}
        onTouchEnd={() => press.current && clearTimeout(press.current)}
        onTouchMove={() => press.current && clearTimeout(press.current)}
        className={clsx(
          "flex items-end gap-2",
          mine && "flex-row-reverse",
          !swipe.dragging &&
            "transition-transform duration-120 ease-standard motion-reduce:transition-none",
        )}
      >
        {!mine ? (
          <Face
            src={message.sender?.avatar_url}
            name={message.sender?.display_name ?? "Apparule account"}
            size={24}
          />
        ) : null}
        <div className="flex flex-col gap-1.5">
          {storyReply ? (
            <>
              <span className="text-micro text-text-2">
                {t("Replied to a story")}
              </span>
              {story?.available === false ? (
                <span className="grid h-[86px] w-12 place-items-center rounded-card bg-raised px-1 text-center text-micro leading-3 text-text-2">
                  {t("Story no longer available")}
                </span>
              ) : story?.thumb_url ? (
                <span className="relative block h-[86px] w-12 overflow-hidden rounded-card bg-border">
                  <Image
                    src={story.thumb_url}
                    alt={t("The story")}
                    fill
                    sizes="48px"
                    className="object-cover"
                  />
                </span>
              ) : null}
            </>
          ) : null}
          {quote ? (
            <QuoteChip quote={quote} mine={mine} onJumpTo={onJumpTo} />
          ) : null}
          {content}
        </div>
        {replyable ? (
          <Pressable
            type="button"
            aria-label={t("Reply")}
            onClick={() => onReply?.(entry)}
            className="grid size-8 shrink-0 cursor-pointer place-items-center rounded-pill text-text-2 opacity-0 transition-opacity duration-120 ease-standard hover:bg-hover focus-visible:opacity-100 group-hover:opacity-100 active:bg-pressed motion-reduce:transition-none [@media(pointer:coarse)]:hidden"
          >
            <Reply size={16} aria-hidden />
          </Pressable>
        ) : null}
        {actionable ? (
          <Pressable
            type="button"
            aria-label={t("Message options")}
            onClick={open}
            className="grid size-8 shrink-0 place-items-center rounded-pill text-text-2 opacity-0 transition-opacity duration-120 ease-standard hover:bg-hover focus-visible:opacity-100 group-hover:opacity-100 active:bg-pressed motion-reduce:transition-none [@media(pointer:coarse)]:hidden"
          >
            <Ellipsis size={16} aria-hidden />
          </Pressable>
        ) : null}
      </div>
      {reaction ? (
        <span
          data-testid="reaction"
          className="flex h-6 items-center gap-1 rounded-pill border border-border bg-bg px-2 text-micro text-text-2"
        >
          <span aria-hidden="true">{reaction}</span>
          <span>1</span>
        </span>
      ) : null}
      {mine ? (
        state === "failed" ? (
          <Pressable
            type="button"
            onClick={() => onRetry(message.id)}
            className="flex items-center gap-1 text-micro text-error"
          >
            <CircleAlert size={12} aria-hidden />

            {t("Not sent. Tap to retry")}
          </Pressable>
        ) : (
          <span className="text-micro text-text-2">
            {state === "starting"
              ? t(SAFETY_STARTING_LINE)
              : state === "sending"
                ? t("Sending…")
                : t("Sent")}
          </span>
        )
      ) : null}
      {photos.length > 0 ? (
        <PhotoLightbox
          photos={photos}
          index={viewing}
          onClose={() => setViewing(null)}
        />
      ) : null}
    </div>
  );
}

/** The other side is typing (MI-17): three accent dots in a bubble. */
export function TypingBubble({
  src,
  name,
}: {
  src?: string | null;
  name: string;
}) {
  const t = useT();
  return (
    <div
      data-testid="typing-bubble"
      role="status"
      aria-label={t("{name} is typing", { name: name })}
      className="flex items-end gap-2 px-page py-1"
    >
      <Face src={src} name={name} size={24} />
      <span
        className={clsx(
          "flex h-[34px] w-[54px] items-center justify-center gap-1 bg-border",
          RECEIVED_SHAPE,
        )}
      >
        {[0, 1, 2].map((i) => (
          <span
            key={i}
            className="size-1.5 rounded-pill bg-accent animate-[typing-pulse_1.2s_ease-in-out_infinite] motion-reduce:animate-none"
            style={{ animationDelay: `${i * 150}ms` }}
          />
        ))}
      </span>
    </div>
  );
}

/** Date Divider: a raised pill with the day. */
export function DateDivider({ label }: { label: string }) {
  return (
    <div className="flex items-center justify-center py-2.5">
      <span className="rounded-pill bg-raised px-3 py-1 text-micro text-text-2">
        {label}
      </span>
    </div>
  );
}
