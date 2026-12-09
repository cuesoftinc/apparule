"use client";

// /dashboard/messages — pages.md D-7, laid out as the Figma Web Messages
// master and Instagram's web inbox: the Messages frame (see
// messages-frame.ts) is edge to edge beside the rail, not the scaffold's
// 1200 px column. Under 744 one pane at a time (the phone screens); from
// 744 to 879 one pane at a time beside the rail (the inbox, or the open
// chat with its back arrow); from 880 the inbox (340, 400 from 1280) beside
// the open chat or the "Your messages" prompt. With no conversation at all
// the page is its title and the "No messages yet" state centred in the
// space left; every other state sits in its own pane.
import clsx from "clsx";
import { usePathname, useRouter } from "next/navigation";
import { useMemo, useRef, useState, type ReactNode } from "react";
import { useInbox } from "@/controllers/use-inbox";
import type { InboxFolder } from "@/models/repositories/messages-repo";
import { InboxPane } from "./InboxPane";
import { MESSAGES_FRAME, MESSAGES_SINGLE_PANE } from "./messages-frame";
import { MessagesContext } from "./messages-context";
import { PeopleDialog } from "./PeopleDialog";

export function selectedConversation(pathname: string): string | null {
  const match = /^\/dashboard\/messages\/([^/]+)/.exec(pathname);
  return match ? decodeURIComponent(match[1]!) : null;
}

export function MessagesLayout({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const selectedId = selectedConversation(pathname);
  const [folder, setFolder] = useState<InboxFolder>("primary");
  const [query, setQuery] = useState("");
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [composeOpen, setComposeOpen] = useState(false);
  const inbox = useInbox(folder);

  const empty = !inbox.loading && !inbox.error && inbox.items.length === 0;
  // Bare only once Requests is known to hold nothing, read or unread: the
  // folder tabs stay while any request waits, or while that is unknown, so a
  // request is never out of reach.
  const bare =
    folder === "primary" &&
    empty &&
    selectedId === null &&
    inbox.hasRequests === false;
  // What the inbox shows changed: the prompt beside it re-measures its line.
  const listKey = [
    folder,
    inbox.loading,
    inbox.error,
    inbox.items.length,
    query,
    unreadOnly,
  ].join("|");

  // Order threads seen in any folder keep opening as order threads.
  const knownOrders = useRef(new Set<string>());
  const orderIds = useMemo(() => {
    for (const item of inbox.items) {
      if (item.kind === "order") knownOrders.current.add(item.id);
    }
    return new Set(knownOrders.current);
  }, [inbox.items]);

  const ctx = useMemo(
    () => ({
      openCompose: () => setComposeOpen(true),
      inboxLoading: inbox.loading && folder === "primary",
      listKey,
      orderIds,
    }),
    [inbox.loading, folder, listKey, orderIds],
  );

  const inboxPane = (
    <InboxPane
      folder={folder}
      onFolder={setFolder}
      items={inbox.items}
      loading={inbox.loading}
      error={inbox.error}
      hasMore={inbox.hasMore}
      requestsUnread={inbox.unread.requests > 0}
      query={query}
      onQuery={setQuery}
      unreadOnly={unreadOnly}
      onUnreadOnly={setUnreadOnly}
      selectedId={selectedId}
      onRetry={() => void inbox.reload()}
      onLoadMore={() => void inbox.loadMore()}
      onCompose={() => setComposeOpen(true)}
      bare={bare}
    />
  );

  return (
    <MessagesContext.Provider value={ctx}>
      <div
        data-testid="messages"
        data-messages-frame=""
        data-layout={bare ? "single" : "panes"}
        className={clsx(
          "flex min-h-0",
          selectedId === null ? "h-[calc(100dvh-6rem)] md:h-dvh" : "h-dvh",
        )}
      >
        {bare ? (
          <div
            className={clsx(
              "flex min-w-0 flex-1 flex-col",
              MESSAGES_SINGLE_PANE,
            )}
          >
            {inboxPane}
          </div>
        ) : (
          <>
            <div
              data-messages-list=""
              className={clsx(
                "min-w-0 flex-col",
                MESSAGES_FRAME.list,
                MESSAGES_SINGLE_PANE,
                selectedId === null
                  ? "flex flex-1 min-[880px]:flex-none"
                  : "hidden min-[880px]:flex",
              )}
            >
              {inboxPane}
            </div>
            <div
              data-messages-detail=""
              className={clsx(
                "min-w-0 flex-1 flex-col",
                MESSAGES_SINGLE_PANE,
                selectedId === null ? "hidden min-[880px]:flex" : "flex",
              )}
            >
              {children}
            </div>
          </>
        )}
      </div>
      <PeopleDialog
        open={composeOpen}
        onOpenChange={setComposeOpen}
        mode="message"
        onCreated={(conversation) =>
          router.push(`/dashboard/messages/${conversation.id}`)
        }
      />
    </MessagesContext.Provider>
  );
}
