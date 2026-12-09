"use client";

// Inbox controller (DM1, DM2): one folder at a time, a refresh on every socket
// ping and, while the socket is down, a quiet refresh every 15 s while the
// screen is open (api.md §2.5: the poll the app falls back to), the
// unread counts for the Requests dot, and whether Requests holds anything at
// all while Primary is empty (an empty Primary waits for that answer, so the
// page draws its layout once). A folder's answer that lands after the person
// has switched folders is dropped.
import { useCallback, useEffect, useRef, useState } from "react";
import type { InboxItem, UnreadCounts } from "@/models";
import {
  messagesRepo,
  type InboxFolder,
} from "@/models/repositories/messages-repo";
import { hiddenConversations } from "@/lib/hidden-conversations";
import { useOnBlockChange } from "./block-events";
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
            setState({
              folder,
              items: page.items,
              failed: false,
              next: page.next_cursor,
            });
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
              : { folder, items: [], failed: true, next: null },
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

  const loadMore = useCallback(() => {
    const cursor = state?.folder === folder ? state.next : null;
    if (!cursor) return Promise.resolve();
    return messagesRepo.inbox(folder, cursor).then(
      (page) =>
        setState((prev) =>
          shown.current === folder && prev && prev.folder === folder
            ? {
                ...prev,
                items: [...prev.items, ...page.items],
                next: page.next_cursor,
              }
            : prev,
        ),
      () => undefined,
    );
  }, [folder, state]);

  const current = state && state.folder === folder ? state : null;
  const hidden = hiddenConversations();
  return {
    items: (current?.items ?? []).filter((item) => !hidden.has(item.id)),
    loading: current === null,
    error: current?.failed === true,
    hasMore: Boolean(current?.next),
    unread,
    /** Requests holds a conversation (read or not); null until known. */
    hasRequests,
    reload,
    loadMore,
  };
}
