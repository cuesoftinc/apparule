"use client";

// Message Bubble — Figma 278:2027: received bubbles take the hairline fill
// with a 4 px corner at the foot toward the sender, sent bubbles the accent;
// kinds text, story reply, shared look, image, deleted and system; a sent
// bubble carries its delivery line (Sending…, Sent, Not sent. Tap to retry).
// The bubble opens the Message actions from a hover control, a long press or
// the context menu.
import clsx from "clsx";
import Image from "next/image";
import { Ban, CircleAlert, Ellipsis } from "lucide-react";
import { useRef } from "react";
import type { ChatMessage } from "@/models";
import type { ChatEntry } from "@/controllers/use-conversation";
import { Face } from "./parts";
import { SharedLookCard } from "./SharedLookCard";

const LONG_PRESS_MS = 450;

const RECEIVED_SHAPE = "rounded-[20px] rounded-bl-[4px]";
const SENT_SHAPE = "rounded-[20px] rounded-br-[4px]";

export interface ChatBubbleProps {
  entry: ChatEntry;
  /** The reply this message answers, when it is in the loaded thread. */
  replyTo?: ChatMessage;
  reaction?: string;
  onActions: (entry: ChatEntry, anchor: DOMRect) => void;
  onRetry: (key: string) => void;
}

function Body({
  entry,
  replyTo,
}: {
  entry: ChatEntry;
  replyTo?: ChatMessage;
}) {
  const { message, mine } = entry;
  const quote = replyTo?.deleted ? null : (replyTo?.body ?? null);
  return (
    <>
      {quote ? (
        <span
          data-testid="reply-quote"
          className={clsx(
            "mb-1 block max-w-[232px] truncate border-l-2 pl-2 text-micro",
            mine ? "border-on-accent/60 text-on-accent/80" : "border-accent text-text-2",
          )}
        >
          {quote}
        </span>
      ) : null}
      <span className="block max-w-[232px] whitespace-pre-wrap break-words text-body">
        {message.body}
      </span>
    </>
  );
}

export function ChatBubble({
  entry,
  replyTo,
  reaction,
  onActions,
  onRetry,
}: ChatBubbleProps) {
  const { message, mine, state } = entry;
  const press = useRef<ReturnType<typeof setTimeout> | null>(null);
  const holder = useRef<HTMLDivElement | null>(null);
  const side = mine ? "sent" : "received";
  const actionable = state !== "failed" && state !== "sending";

  const open = () => {
    const rect = holder.current?.getBoundingClientRect();
    if (rect && actionable) onActions(entry, rect);
  };

  if (message.kind === "system") {
    return (
      <div className="flex justify-center px-4 py-1.5">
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
        This message was deleted
      </span>
    );
  } else if (shared) {
    content = <SharedLookCard postId={shared.id} side={side} />;
  } else if (message.kind === "image" && message.image_url) {
    content = (
      <span
        className={clsx(
          "relative block h-48 w-56 max-w-full overflow-hidden",
          mine ? SENT_SHAPE : RECEIVED_SHAPE,
        )}
      >
        <Image
          src={message.image_url}
          alt="Photo in the chat"
          fill
          sizes="224px"
          className="object-cover"
        />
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
          state === "sending" && "opacity-70",
        )}
      >
        <Body entry={entry} replyTo={replyTo} />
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
        "group flex flex-col gap-1 px-4 py-0.5",
        mine ? "items-end" : "items-start",
      )}
    >
      <div
        ref={holder}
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
              <span className="text-micro text-text-2">Replied to a story</span>
              {story?.available === false ? (
                <span className="grid h-[86px] w-12 place-items-center rounded-card bg-raised px-1 text-center text-[10px] leading-3 text-text-2">
                  Story no longer available
                </span>
              ) : story?.thumb_url ? (
                <span className="relative block h-[86px] w-12 overflow-hidden rounded-card bg-border">
                  <Image
                    src={story.thumb_url}
                    alt="The story"
                    fill
                    sizes="48px"
                    className="object-cover"
                  />
                </span>
              ) : null}
            </>
          ) : null}
          {content}
        </div>
        {actionable ? (
          <button
            type="button"
            aria-label="Message options"
            onClick={open}
            className="grid size-8 shrink-0 place-items-center rounded-pill text-text-2 opacity-0 transition-opacity duration-120 ease-standard hover:bg-hover focus-visible:opacity-100 group-hover:opacity-100 active:bg-pressed motion-reduce:transition-none [@media(pointer:coarse)]:hidden"
          >
            <Ellipsis size={16} aria-hidden />
          </button>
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
          <button
            type="button"
            onClick={() => onRetry(message.id)}
            className="flex items-center gap-1 text-micro text-error"
          >
            <CircleAlert size={12} aria-hidden />
            Not sent. Tap to retry
          </button>
        ) : (
          <span className="text-micro text-text-2">
            {state === "sending" ? "Sending…" : "Sent"}
          </span>
        )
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
  return (
    <div
      data-testid="typing-bubble"
      role="status"
      aria-label={`${name} is typing`}
      className="flex items-end gap-2 px-4 py-1"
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
