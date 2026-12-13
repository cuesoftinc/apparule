"use client";

// The states of a chat pane besides the thread: the Loading skeleton
// (alternating bubbles), the "Say hello" intro of an empty chat and the
// "Couldn’t load new messages" banner above saved messages.
import { ButtonLink } from "@/components/ui/Button";
import { CircleAlert } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { Face } from "./parts";
import { useT } from "@/i18n/I18nProvider";

/** Alternating received and sent bubbles, as the thread draws them. */
export function ChatBubblesSkeleton({ count = 4 }: { count?: number }) {
  return (
    <div aria-hidden="true" className="flex flex-col gap-4 px-page py-2">
      {Array.from({ length: count }, (_, i) => i % 2 === 1).map((sent, i) => (
        <div
          key={i}
          className={sent ? "flex justify-end" : "flex items-end gap-2"}
        >
          {sent ? null : (
            <span className="size-6 shrink-0 rounded-pill bg-border" />
          )}
          <span
            className={
              sent
                ? "h-8 w-[142px] rounded-2xl bg-border"
                : "h-8 w-[156px] rounded-2xl bg-border"
            }
          />
        </div>
      ))}
    </div>
  );
}

/** The thread loading: the day pill, then bubbles at the loaded bubbles' heights (two lines, then one), received and sent in turn. */
export function ChatSkeleton() {
  const t = useT();
  const bubbles: { sent: boolean; tall: boolean }[] = [
    { sent: false, tall: true },
    { sent: true, tall: true },
    { sent: false, tall: false },
    { sent: true, tall: false },
  ];
  return (
    <div
      role="status"
      aria-label={t("Loading messages")}
      data-testid="chat-skeleton"
      className="flex flex-1 flex-col gap-4 overflow-hidden px-page pt-4"
    >
      <span
        aria-hidden="true"
        className="h-6 w-16 self-center rounded-pill bg-border"
      />
      {bubbles.map(({ sent, tall }, i) => (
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
              (tall ? "h-14 " : "h-8 ") +
              (sent ? "w-[250px] " : "w-[220px] ") +
              "rounded-2xl bg-border"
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
        <ButtonLink
          kind="secondary"
          size="md"
          href={profileHref}
          className="mt-3 w-40"
        >
          {t("View Profile")}
        </ButtonLink>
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
      className="flex shrink-0 items-center gap-3 border-b border-border px-page py-2.5"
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
      <Button kind="secondary" size="sm" onClick={onRetry}>
        {t("Try Again")}
      </Button>
    </div>
  );
}
