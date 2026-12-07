"use client";

// The right pane at /dashboard/messages: the "Your messages" prompt, or the
// chat skeleton while the inbox is still loading.
import clsx from "clsx";
import { Composer } from "./Composer";
import { ChatSkeleton } from "./ChatStates";
import { NoChatSelected } from "./InboxPane";
import { MESSAGES_FRAME } from "./messages-frame";
import { useMessages } from "./messages-context";

export function MessagesHome() {
  const { openCompose, inboxLoading } = useMessages();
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
          className="flex h-14 shrink-0 items-center gap-3 border-b border-border px-4"
        >
          <span className="size-8 rounded-pill bg-border" />
          <span className="flex flex-col gap-1.5">
            <span className="h-2.5 w-24 rounded-pill bg-border" />
            <span className="h-2 w-16 rounded-pill bg-border" />
          </span>
        </header>
        <ChatSkeleton />
        <Composer
          onSend={() => undefined}
          onPhoto={() => undefined}
          lockedReason="Message"
        />
      </div>
    );
  }
  return <NoChatSelected onNew={openCompose} />;
}
