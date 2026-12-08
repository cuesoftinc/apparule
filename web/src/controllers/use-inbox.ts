"use client";

// Inbox controller (DM1, DM2): one folder at a time, a quiet refresh every 15 s
// while the screen is open (api.md §2.5: the poll the app falls back to), the
// unread counts for the Requests dot, and whether Requests holds anything at
// all while Primary is empty. A folder's answer that lands after the person
// has switched folders is dropped.
import { useCallback, useEffect, useRef, useState } from "react";
import type { InboxItem, UnreadCounts } from "@/models";
import {
  messagesRepo,
  type InboxFolder,
} from "@/models/repositories/messages-repo";
import { useOnBlockChange } from "./block-events";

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

  const load = useCallback(() => {
    const current = () => shown.current === folder;
    const probeRequests = (primaryEmpty: boolean) => {
      if (!primaryEmpty) return Promise.resolve();
      return messagesRepo.inbox("requests").then(
        (page) => current() && setHasRequests(page.items.length > 0),
        () => current() && setHasRequests(null),
      );
    };
    return Promise.all([
      messagesRepo.inbox(folder).then(
        (page) => {
          if (!current()) return;
          setState({
            folder,
            items: page.items,
            failed: false,
            next: page.next_cursor,
          });
          if (folder === "requests") setHasRequests(page.items.length > 0);
          return probeRequests(folder === "primary" && page.items.length === 0);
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
    const timer = setInterval(() => void load(), INBOX_POLL_MS);
    const onRefresh = () => void load();
    window.addEventListener(INBOX_REFRESH_EVENT, onRefresh);
    return () => {
      clearInterval(timer);
      window.removeEventListener(INBOX_REFRESH_EVENT, onRefresh);
    };
  }, [load, folder]);

  const reload = useCallback(() => {
    setState(null);
    return load();
  }, [load]);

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
  return {
    items: current?.items ?? [],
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
