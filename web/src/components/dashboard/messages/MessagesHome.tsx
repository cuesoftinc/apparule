"use client";

// The right pane at /dashboard/messages: the "Your messages" prompt, or the
// chat skeleton while the inbox is still loading. The prompt's state area
// always starts where the inbox's body starts (under its search and tabs),
// so a state shown in the inbox sits on the prompt's line and the prompt
// stays put when the inbox changes folder or filter.
import clsx from "clsx";
import { useLayoutEffect, useRef, useState } from "react";
import { Composer } from "@/components/ui/Composer";
import { ChatSkeleton } from "./ChatStates";
import { NoChatSelected } from "./InboxPane";
import { MESSAGES_FRAME } from "./messages-frame";
import { useMessages } from "./messages-context";
import { useT } from "@/i18n/I18nProvider";

function useInboxStateTop(listKey: string) {
  const ref = useRef<HTMLDivElement | null>(null);
  const [inset, setInset] = useState(0);
  useLayoutEffect(() => {
    const pane = ref.current;
    const frame = pane?.closest("[data-messages-frame]");
    if (!pane || !frame) return;
    const state = frame.querySelector("[data-messages-list] [data-inbox-body]");
    const measure = () => {
      const own = pane.getBoundingClientRect();
      const r = state?.getBoundingClientRect();
      setInset(
        r && r.width > 0 && own.width > 0 ? Math.max(0, r.top - own.top) : 0,
      );
    };
    measure();
    const observer =
      state && typeof ResizeObserver !== "undefined"
        ? new ResizeObserver(measure)
        : null;
    if (state) observer?.observe(state);
    window.addEventListener("resize", measure);
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, [listKey]);
  return { ref, inset };
}

export function MessagesHome() {
  const t = useT();
  const { openCompose, inboxLoading, listKey } = useMessages();
  const { ref, inset } = useInboxStateTop(listKey);
  if (inboxLoading) {
    return (
      <div
        className={clsx(
          "flex min-h-0 flex-1 flex-col pt-2",
          MESSAGES_FRAME.paneTop,
        )}
      >
        <header
          aria-hidden="true"
          className="flex h-14 shrink-0 items-center gap-3 border-b border-border px-page"
        >
          <span className="size-8 rounded-pill bg-border" />
          <span className="flex flex-col gap-1.5">
            <span className="h-2.5 w-24 rounded-pill bg-border" />
            <span className="h-2 w-16 rounded-pill bg-border" />
          </span>
        </header>
        <ChatSkeleton />
        <Composer
          className="[&>*]:max-w-none"
          onSend={() => undefined}
          lockedReason={t("Message")}
        />
      </div>
    );
  }
  return (
    <div ref={ref} className="flex min-h-0 flex-1 flex-col">
      <NoChatSelected onNew={openCompose} topInset={inset} />
    </div>
  );
}
