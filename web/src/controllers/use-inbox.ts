"use client";

// Inbox controller (DM1, DM2): one folder at a time, a refresh on every socket
// ping and, while the socket is down, a quiet refresh every 15 s while the
// screen is open (api.md §2.5: the poll the app falls back to), the
// unread counts for the Requests dot, and whether Requests holds anything at
// all while Primary is empty (an empty Primary waits for that answer, so the
// page draws its layout once). A folder's answer that lands after the person
// has switched folders is dropped.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Page } from "@/lib/api";
import type { InboxItem, UnreadCounts } from "@/models";
import {
  messagesRepo,
  type InboxFolder,
} from "@/models/repositories/messages-repo";
import { hiddenConversations } from "@/lib/hidden-conversations";
import { useOnBlockChange } from "./block-events";
import { useRefreshOnFocus } from "./use-refresh-on-focus";
import {
  pollEvery,
  useRealtimeConnected,
  useRealtimeFrames,
} from "./use-realtime";

export const INBOX_POLL_MS = 15_000;
/** A thread tells the open inbox to refresh at once (a send, an answer). */
export const INBOX_REFRESH_EVENT = "apparule:inbox-refresh";

interface InboxState {
  folder: InboxFolder;
  items: InboxItem[];
  failed: boolean;
  next: string | null;
  /** The rows page one answered with; a refresh swaps these and keeps the pages after them. */
  firstIds: Set<string>;
  more: "idle" | "loading" | "failed";
}

/** Page one read again: it replaces the first page and keeps the pages loaded after it. */
function withFirstPage(
  prev: InboxState | null,
  folder: InboxFolder,
  page: Page<InboxItem>,
): InboxState {
  const firstIds = new Set(page.items.map((i) => i.id));
  if (!prev || prev.folder !== folder || prev.failed) {
    return {
      folder,
      items: page.items,
      failed: false,
      next: page.next_cursor ?? null,
      firstIds,
      more: "idle",
    };
  }
  const tail = prev.items.filter(
    (i) => !prev.firstIds.has(i.id) && !firstIds.has(i.id),
  );
  return {
    folder,
    items: [...page.items, ...tail],
    failed: false,
    next: tail.length === 0 ? (page.next_cursor ?? null) : prev.next,
    firstIds,
    more: prev.more,
  };
}

export function useInbox(folder: InboxFolder) {
  const [state, setState] = useState<InboxState | null>(null);
  const [unread, setUnread] = useState<UnreadCounts>({
    primary: 0,
    requests: 0,
  });
  // true or false once Requests has been read; null while unknown or failed
  const [hasRequests, setHasRequests] = useState<boolean | null>(null);
  const shown = useRef(folder);
  const connected = useRealtimeConnected();

  const load = useCallback(() => {
    const current = () => shown.current === folder;
    return Promise.all([
      messagesRepo.inbox(folder).then(
        (page) => {
          if (!current()) return;
          const commit = () => {
            if (!current()) return;
            setState((prev) => withFirstPage(prev, folder, page));
          };
          if (folder === "requests") {
            setHasRequests(page.items.length > 0);
            commit();
            return;
          }
          if (page.items.length > 0) {
            commit();
            return;
          }
          // An empty Primary is shown only once Requests has answered (in
          // one render with it): until then the inbox stays loading, so a
          // new account never sees the two panes and then the bare page.
          return messagesRepo.inbox("requests").then(
            (requests) => {
              if (!current()) return;
              setHasRequests(requests.items.length > 0);
              commit();
            },
            () => {
              if (!current()) return;
              setHasRequests(null);
              commit();
            },
          );
        },
        () => {
          if (!current()) return;
          setState((prev) =>
            prev && prev.folder === folder && prev.items.length > 0
              ? prev
              : {
                  folder,
                  items: [],
                  failed: true,
                  next: null,
                  firstIds: new Set(),
                  more: "idle",
                },
          );
        },
      ),
      messagesRepo.unread().then(setUnread, () => undefined),
    ]).then(() => undefined);
  }, [folder]);

  useEffect(() => {
    shown.current = folder;
    void load();
    const timer = setInterval(
      () => void load(),
      pollEvery(connected, INBOX_POLL_MS),
    );
    const onRefresh = () => void load();
    window.addEventListener(INBOX_REFRESH_EVENT, onRefresh);
    return () => {
      clearInterval(timer);
      window.removeEventListener(INBOX_REFRESH_EVENT, onRefresh);
    };
  }, [load, folder, connected]);

  const reload = useCallback(() => {
    setState(null);
    return load();
  }, [load]);

  // A ping says a conversation changed; the rows are read again.
  useRealtimeFrames((frame) => {
    if (frame.t === "inbox.updated") void load();
  });

  // The post-block step: a blocked person's direct chat leaves the inbox.
  useOnBlockChange(() => void load());

  // A return to the tab reads page one again; the pages below stay.
  useRefreshOnFocus(() => void load());

  const moreBusy = useRef(false);
  const loadMore = useCallback(() => {
    const cursor = state?.folder === folder ? state.next : null;
    if (!cursor || moreBusy.current) return Promise.resolve();
    moreBusy.current = true;
    setState((prev) =>
      prev && prev.folder === folder ? { ...prev, more: "loading" } : prev,
    );
    return messagesRepo.inbox(folder, cursor).then(
      (page) => {
        moreBusy.current = false;
        setState((prev) =>
          shown.current === folder && prev && prev.folder === folder
            ? {
                ...prev,
                items: [
                  ...prev.items,
                  ...page.items.filter(
                    (i) => !prev.items.some((p) => p.id === i.id),
                  ),
                ],
                next: page.next_cursor ?? null,
                more: "idle",
              }
            : prev,
        );
      },
      () => {
        moreBusy.current = false;
        setState((prev) =>
          prev && prev.folder === folder ? { ...prev, more: "failed" } : prev,
        );
      },
    );
  }, [folder, state]);

  const current = state && state.folder === folder ? state : null;
  const hidden = hiddenConversations();
  return {
    items: (current?.items ?? []).filter((item) => !hidden.has(item.id)),
    loading: current === null,
    error: current?.failed === true,
    hasMore: Boolean(current?.next),
    loadingMore: current?.more === "loading",
    loadMoreFailed: current?.more === "failed",
    unread,
    /** Requests holds a conversation (read or not); null until known. */
    hasRequests,
    reload,
    loadMore,
  };
}
