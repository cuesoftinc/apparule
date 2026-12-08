"use client";

// Notifications (C10 on the web): the activity list behind the rail's dot.
// Rows unread when the page opened lead under New, the rest follow under
// Earlier with their dots for the visit, and the visit marks them read so the
// rail's dot clears. A row opens what
// it names; a report decision ("We acted on the post you reported") is the
// answer Report Sent promised and opens nothing.
import { useRouter } from "next/navigation";
import { useEffect } from "react";
import { LiveColumn, SectionHead } from "@/components/live/live-parts";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { NotificationRow } from "@/components/ui/NotificationRow";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useNotifications } from "@/controllers/use-notifications";
import type { Notification } from "@/models";

/** Where a row opens, or null when it names nothing to open. */
export function notificationHref(n: Notification): string | null {
  switch (n.kind) {
    case "like":
    case "comment":
      return `/p/${encodeURIComponent(n.payload_ref)}`;
    case "follow":
      return n.actor
        ? `/dashboard/${encodeURIComponent(n.actor.username)}`
        : null;
    case "quote":
    case "status_change":
      return `/dashboard/orders/${encodeURIComponent(n.payload_ref)}`;
    case "payout":
      return "/dashboard/earnings";
    default:
      return null;
  }
}

function Header() {
  return (
    <header className="grid h-[76px] grid-cols-[1fr_auto_1fr] items-center pt-4">
      <span />
      <h1 className="text-body-lg font-bold text-text">Notifications</h1>
      <span />
    </header>
  );
}

function ListSkeleton() {
  return (
    <div aria-hidden data-testid="notifications-skeleton" className="mt-2">
      {[0, 1, 2, 3, 4].map((i) => (
        <div key={i} className="flex items-center gap-3 px-4 py-3">
          <span className="size-2 shrink-0" />
          <Skeleton kind="avatar" className="size-11" />
          <span className="min-w-0 flex-1">
            <SkeletonBlock className="h-3 w-3/4 rounded-pill" />
            <SkeletonBlock className="mt-2 h-2 w-12 rounded-pill" />
          </span>
        </div>
      ))}
    </div>
  );
}

export function NotificationsScreen() {
  const router = useRouter();
  const {
    notifications,
    unreadAtLoad,
    unreadCount,
    loading,
    error,
    reload,
    markAllRead,
  } = useNotifications();

  // MI-16: the visit clears the dot; this visit keeps its New group.
  useEffect(() => {
    if (!loading && unreadCount > 0) void markAllRead();
  }, [loading, unreadCount, markAllRead]);

  const fresh = notifications.filter((n) => unreadAtLoad?.has(n.id));
  const earlier = notifications.filter((n) => !unreadAtLoad?.has(n.id));
  const row = (n: Notification) => {
    const href = notificationHref(n);
    return (
      <li key={n.id}>
        <NotificationRow
          // This visit keeps the dots it opened with, as the app does.
          notification={unreadAtLoad?.has(n.id) ? { ...n, read_at: null } : n}
          className="rounded-card"
          onOpen={href ? () => router.push(href) : undefined}
        />
      </li>
    );
  };

  const state = loading
    ? "loading"
    : error
      ? "error"
      : notifications.length === 0
        ? "empty"
        : "ready";
  return (
    <LiveColumn testId="notifications" state={state}>
      <Header />
      {state === "loading" ? <ListSkeleton /> : null}
      {state === "error" ? (
        <ErrorState
          className="my-auto"
          title="Couldn't load notifications"
          onRetry={() => void reload()}
        />
      ) : null}
      {state === "empty" ? (
        <EmptyState
          className="my-auto"
          context="notifications"
          onCta={() => router.push("/dashboard")}
        />
      ) : null}
      {state === "ready" ? (
        <>
          {fresh.length > 0 ? (
            <section aria-label="New">
              <SectionHead title="New" />
              <ul className="mt-2">{fresh.map(row)}</ul>
            </section>
          ) : null}
          {earlier.length > 0 ? (
            <section aria-label="Earlier">
              <SectionHead title="Earlier" />
              <ul className="mt-2">{earlier.map(row)}</ul>
            </section>
          ) : null}
        </>
      ) : null}
    </LiveColumn>
  );
}
