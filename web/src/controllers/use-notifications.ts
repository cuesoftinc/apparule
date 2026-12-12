"use client";

// Notifications controller — activity list + unread badge (MI-16: badge
// clears on visit via markAllRead). Opening the Notifications page marks
// everything read on the server (markVisited) while that page keeps its own
// snapshot, so this visit still shows which rows were new, as the mobile app
// does; every other instance (the rail and bell dots) clears at once.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import type { Notification, NotificationKind } from "@/models";
import { PARENT_CONSENT_NOTICES } from "@/models/entities/notification";
import { notificationsRepo } from "@/models/repositories/notifications-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import { onBlockChange } from "./block-events";

/** Window event: the Notifications page marked everything read. */
const READ_EVENT = "apparule:notifications-read";

/** Kinds that light the Orders rail badge (MI-16). */
export const ORDER_NOTIFICATION_KINDS: readonly NotificationKind[] = [
  "quote",
  "status_change",
  "payout",
];

/** The shell's badge reads after the screen's own data has started, not beside it. */
const BADGE_READ_DELAY_MS = 2500;

export function useNotifications({ deferLoad = false } = {}) {
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const { refreshAccount } = useAuth();
  const lastNotice = useRef<string | null>(null);
  const self = useRef({});

  // Another instance marked everything read: clear this one's unread rows.
  useEffect(() => {
    const onRead = (event: Event) => {
      if ((event as CustomEvent).detail === self.current) return;
      const now = new Date().toISOString();
      setNotifications((prev) =>
        prev.map((n) => (n.read_at === null ? { ...n, read_at: now } : n)),
      );
    };
    window.addEventListener(READ_EVENT, onRead);
    return () => window.removeEventListener(READ_EVENT, onRead);
  }, []);

  // A new parent approval notice reads the account again, so Settings and
  // the hold show the answer.
  useEffect(() => {
    const newest = notifications
      .filter((n) => PARENT_CONSENT_NOTICES.includes(n.kind))
      .sort((a, b) => b.created_at.localeCompare(a.created_at))[0];
    if (!newest || newest.read_at !== null) return;
    if (lastNotice.current !== newest.id) void refreshAccount();
    lastNotice.current = newest.id;
  }, [notifications, refreshAccount]);

  // Effect-safe fetch (react-hooks/set-state-in-effect): setState only in
  // promise callbacks; reload() re-arms loading from event handlers.
  const load = useCallback(
    () =>
      notificationsRepo.list().then(
        (page) => {
          setNotifications(page.items);
          setError(null);
          setLoading(false);
        },
        (e: unknown) => {
          setError(
            e instanceof Error ? e.message : "Failed to load notifications",
          );
          setLoading(false);
        },
      ),
    [],
  );

  useEffect(() => {
    if (!deferLoad) {
      void load();
      return;
    }
    const timer = window.setTimeout(() => void load(), BADGE_READ_DELAY_MS);
    return () => window.clearTimeout(timer);
  }, [load, deferLoad]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(null);
    return load();
  }, [load]);

  // The post-block step: the blocked person's activity leaves at once, and
  // the rows still listed keep this visit's read state.
  useEffect(
    () =>
      onBlockChange(() => {
        notificationsRepo.list().then(
          (page) =>
            setNotifications((prev) => {
              const seen = new Map(prev.map((n) => [n.id, n.read_at]));
              return page.items.map((n) =>
                seen.has(n.id) ? { ...n, read_at: seen.get(n.id) ?? null } : n,
              );
            }),
          () => {
            // keep the list; the next load converges it
          },
        );
      }),
    [],
  );

  const unreadCount = useMemo(
    () => notifications.filter((n) => n.read_at === null).length,
    [notifications],
  );

  /** Unread order-kind count — the Orders rail badge (MI-16). */
  const ordersBadge = useMemo(
    () =>
      notifications.filter(
        (n) => n.read_at === null && ORDER_NOTIFICATION_KINDS.includes(n.kind),
      ).length,
    [notifications],
  );

  /** MI-16: the badge clears on tab visit — order kinds only. */
  const markOrderKindsRead = useCallback(async () => {
    const ids = notifications
      .filter(
        (n) => n.read_at === null && ORDER_NOTIFICATION_KINDS.includes(n.kind),
      )
      .map((n) => n.id);
    if (ids.length === 0) return;
    const now = new Date().toISOString();
    setNotifications((prev) =>
      prev.map((n) => (ids.includes(n.id) ? { ...n, read_at: now } : n)),
    );
    try {
      await notificationsRepo.markRead(ids);
    } catch {
      // non-fatal: badge re-derives on next load
    }
  }, [notifications]);

  const markAllRead = useCallback(async () => {
    const now = new Date().toISOString();
    setNotifications((prev) =>
      prev.map((n) => (n.read_at === null ? { ...n, read_at: now } : n)),
    );
    try {
      await notificationsRepo.markRead();
    } catch {
      // non-fatal: badge re-derives on next load
    }
  }, []);

  /**
   * The page opened: everything is read on the server and on every other
   * instance; this instance keeps its snapshot (the new rows stay marked).
   */
  const markVisited = useCallback(async () => {
    try {
      await notificationsRepo.markRead();
    } catch {
      // non-fatal: the dots re-derive on the next load
    }
    window.dispatchEvent(new CustomEvent(READ_EVENT, { detail: self.current }));
  }, []);

  /** C10's clear: the row leaves at once and stays gone (DELETE /notifications/{id}); a failure reads the list again so the row returns. */
  const dismiss = useCallback(
    async (id: string) => {
      setNotifications((prev) => prev.filter((n) => n.id !== id));
      try {
        await notificationsRepo.dismiss(id);
      } catch (e) {
        void load();
        throw e;
      }
    },
    [load],
  );

  /** A follow row's Follow Back (MI-7). */
  const followBack = useCallback(
    (username: string) => postsRepo.follow(username),
    [],
  );

  return {
    notifications,
    unreadCount,
    ordersBadge,
    loading,
    error,
    reload,
    markAllRead,
    markOrderKindsRead,
    markVisited,
    dismiss,
    followBack,
  };
}
