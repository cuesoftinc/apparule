"use client";

// The states of a chat pane besides the thread: the Loading skeleton
// (alternating bubbles), the "Say hello" intro of an empty chat, the
// "Couldn’t load new messages" banner above saved messages, and the
// no-access card of a group you left.
import { CircleAlert } from "lucide-react";
import Link from "next/link";
import { Button } from "@/components/ui/Button";
import { Face } from "./parts";

export function ChatSkeleton() {
  return (
    <div
      role="status"
      aria-label="Loading messages"
      data-testid="chat-skeleton"
      className="flex flex-1 flex-col gap-4 overflow-hidden px-4 pt-4"
    >
      {[false, true, false, true].map((sent, i) => (
        <div
          key={i}
          aria-hidden="true"
          className={sent ? "flex justify-end" : "flex items-end gap-2"}
        >
          {sent ? null : (
            <span className="size-6 shrink-0 rounded-pill bg-border" />
          )}
          <span
            className={
              sent
                ? "h-8 w-[142px] rounded-[20px] bg-border"
                : "h-8 w-[156px] rounded-[20px] bg-border"
            }
          />
        </div>
      ))}
    </div>
  );
}

export function ChatIntro({
  name,
  handle,
  src,
  profileHref,
}: {
  name: string;
  /** "@nnekaobi · Lagos" */
  handle: string;
  src?: string | null;
  profileHref?: string;
}) {
  return (
    <div
      data-testid="chat-intro"
      className="flex flex-1 flex-col items-center justify-center gap-1 px-6 text-center"
    >
      <Face src={src} name={name} size={96} />
      <p className="mt-2 font-display text-body-lg font-bold text-text">
        {name}
      </p>
      <p className="text-micro text-text-2">{handle}</p>
      {profileHref ? (
        <Link
          href={profileHref}
          className="mt-3 inline-flex h-11 w-40 items-center justify-center rounded-card bg-raised text-[15px] font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          View Profile
        </Link>
      ) : null}
      <p className="mt-3 text-body font-semibold text-text">Say hello</p>
      <p className="text-micro text-text-2">
        Send a message to start the conversation.
      </p>
    </div>
  );
}

export function StaleBanner({ onRetry }: { onRetry: () => void }) {
  return (
    <div
      role="alert"
      data-testid="stale-banner"
      className="flex shrink-0 items-center gap-3 border-b border-border px-4 py-2.5"
    >
      <CircleAlert size={24} aria-hidden className="shrink-0 text-error" />
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <p className="text-body font-semibold text-text">
          Couldn’t load new messages
        </p>
        <p className="text-micro text-text-2">Showing the messages we saved.</p>
      </div>
      <Button kind="tonal" size="sm" className="h-9 px-4" onClick={onRetry}>
        Try Again
      </Button>
    </div>
  );
}

export function NoAccessCard({ title, body }: { title: string; body: string }) {
  return (
    <div
      role="status"
      data-testid="no-access"
      className="flex flex-1 flex-col items-center justify-center gap-2 px-6 text-center"
    >
      <p className="font-display text-body-lg font-bold text-text">{title}</p>
      <p className="max-w-80 text-body text-text-2">{body}</p>
      <Link
        href="/dashboard/messages"
        className="mt-2 inline-flex h-10 items-center rounded-card bg-raised px-5 text-body font-bold text-text hover:bg-hover active:bg-pressed"
      >
        Back to Messages
      </Link>
    </div>
  );
}
