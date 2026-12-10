"use client";

// The states of a chat pane besides the thread: the Loading skeleton
// (alternating bubbles), the "Say hello" intro of an empty chat and the
// "Couldn’t load new messages" banner above saved messages.
import { CircleAlert } from "lucide-react";
import Link from "next/link";
import { Button } from "@/components/ui/Button";
import { Face } from "./parts";
import { useT } from "@/i18n/I18nProvider";

export function ChatSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-label={t("Loading messages")}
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

// pt-2 matches the composer's own top inset, so the intro sits in the middle
// of the visible gap between the bar and the composer pill.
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
  const t = useT();
  return (
    <div
      data-testid="chat-intro"
      className="flex flex-1 flex-col items-center justify-center gap-1 px-6 pt-2 text-center"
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
          {t("View Profile")}
        </Link>
      ) : null}
      <p className="mt-3 text-body font-semibold text-text">{t("Say hello")}</p>
      <p className="text-micro text-text-2">
        {t("Send a message to start the conversation.")}
      </p>
    </div>
  );
}

export function StaleBanner({ onRetry }: { onRetry: () => void }) {
  const t = useT();
  return (
    <div
      role="alert"
      data-testid="stale-banner"
      className="flex shrink-0 items-center gap-3 border-b border-border px-4 py-2.5"
    >
      <CircleAlert size={24} aria-hidden className="shrink-0 text-error" />
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <p className="text-body font-semibold text-text">
          {t("Couldn’t load new messages")}
        </p>
        <p className="text-micro text-text-2">
          {t("Showing the messages we saved.")}
        </p>
      </div>
      <Button kind="tonal" size="sm" className="h-9 px-4" onClick={onRetry}>
        {t("Try Again")}
      </Button>
    </div>
  );
}
