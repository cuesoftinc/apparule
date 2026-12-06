"use client";

// /dashboard/messages — pages.md D-7: DM1 and DM3 as two panes from 768 px
// (inbox 340, or 400 beside the wide rail, then the open chat or the "Your
// messages" prompt), one pane below it (the inbox, or the open chat). When
// the list has nothing to show (no conversation, or an empty, loading or
// failed Requests folder) the inbox takes the centre as one column.
import clsx from "clsx";
import { usePathname, useRouter } from "next/navigation";
import { useMemo, useState, type ReactNode } from "react";
import { useInbox } from "@/controllers/use-inbox";
import type { InboxFolder } from "@/models/repositories/messages-repo";
import { InboxPane } from "./InboxPane";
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
  const bare = folder === "primary" && empty && selectedId === null;
  const centred =
    selectedId === null &&
    (bare ||
      (folder === "requests" && (inbox.loading || inbox.error || empty)));

  const ctx = useMemo(
    () => ({
      openCompose: () => setComposeOpen(true),
      inboxLoading: inbox.loading && folder === "primary",
    }),
    [inbox.loading, folder],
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
        data-layout={centred ? "single" : "panes"}
        className={clsx(
          "flex min-h-0",
          selectedId === null
            ? "h-[calc(100dvh-6rem)] md:h-dvh"
            : "h-dvh",
        )}
      >
        {centred ? (
          <div className="flex min-w-0 flex-1 justify-center px-8 max-md:px-0">
            <div className="flex min-w-0 max-w-[680px] flex-1 flex-col">
              {inboxPane}
            </div>
          </div>
        ) : (
          <>
            <div
              className={clsx(
                "min-w-0 flex-col md:flex md:w-[340px] md:shrink-0 min-[1264px]:w-[400px]",
                selectedId === null ? "flex flex-1 md:flex-none" : "hidden",
              )}
            >
              {inboxPane}
            </div>
            <div
              className={clsx(
                "min-w-0 flex-1 flex-col md:flex",
                selectedId === null ? "hidden" : "flex",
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
