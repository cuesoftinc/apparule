"use client";

// Dashboard shell (pages.md Part B chrome): left NavRail (collapsed 72 from
// 768px, expanded 244 at ≥1264px), the floating phone tab bar below 768px,
// auth guard, the Messages unread dot (MI-16 — unread order notifications,
// clears on tab visit), the Create chooser (M-11: the rail's Create pillar
// opens the two-option chooser, not a route), and the single <main>
// landmark every screen renders into.
import { useEffect, useMemo, useState, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { useNotifications } from "@/controllers/use-notifications";
import { NavRail, DEFAULT_NAV_ITEMS } from "@/components/ui/NavRail";
import { Spinner } from "@/components/ui/Spinner";
import { CreateChooserSheet } from "./CreateChooserSheet";
import { PhoneTabBar } from "./PhoneChrome";
import { ToastProvider } from "./toast-context";
import { ShellChromeProvider } from "./shell-chrome";

function activeKeyFor(pathname: string, ownUsername: string | null): string {
  if (pathname === "/dashboard") return "home";
  // Hosting (Go Live, a new event) belongs to Create; watching belongs to Explore.
  if (
    pathname.startsWith("/dashboard/live/go") ||
    pathname === "/dashboard/events/new"
  ) {
    return "create";
  }
  if (
    pathname.startsWith("/dashboard/explore") ||
    pathname.startsWith("/dashboard/live") ||
    pathname.startsWith("/dashboard/events") ||
    pathname.startsWith("/dashboard/fashion-weeks")
  ) {
    return "explore";
  }
  if (pathname.startsWith("/dashboard/reels")) return "reels";
  if (pathname.startsWith("/dashboard/messages")) return "messages";
  if (pathname.startsWith("/dashboard/notifications")) return "notifications";
  if (pathname.startsWith("/dashboard/create")) return "create";
  if (pathname.startsWith("/dashboard/orders")) return "orders";
  if (pathname.startsWith("/dashboard/vault")) return "vault";
  if (
    pathname.startsWith("/dashboard/settings") ||
    pathname.startsWith("/dashboard/earnings") ||
    pathname.startsWith("/dashboard/designer") ||
    pathname.startsWith("/dashboard/admin")
  ) {
    return "settings";
  }
  // The ads console and Under Review belong to your profile (pages.md D-7).
  if (
    pathname.startsWith("/dashboard/ads") ||
    pathname.startsWith("/dashboard/review")
  ) {
    return "profile";
  }
  if (
    pathname === "/dashboard/profile" ||
    (ownUsername !== null && pathname === `/dashboard/${ownUsername}`)
  ) {
    return "profile";
  }
  // Another account's profile (`/dashboard/{username}`) keeps You lit, as the
  // phone bar does (Figma Web 03).
  if (/^\/dashboard\/[^/]+\/?$/.test(pathname)) return "profile";
  return "";
}

export function DashboardShell({ children }: { children: ReactNode }) {
  const { status, account } = useAuth();
  const router = useRouter();
  const pathname = usePathname();
  const { ordersBadge, unreadCount, markOrderKindsRead } = useNotifications();
  const [chooserOpen, setChooserOpen] = useState(false);

  // Auth guard: the dashboard is the authenticated app (web-implementation
  // §4) — signed-out visitors land on /signin.
  useEffect(() => {
    if (status === "signed_out") {
      router.replace("/signin");
    }
  }, [status, router]);

  // MI-16: the Orders badge clears on tab visit. Marking flips the badge to
  // 0, so the guard prevents re-runs (no loop despite the changing callback).
  const onOrdersTab =
    pathname.startsWith("/dashboard/orders") ||
    pathname.startsWith("/dashboard/messages");
  useEffect(() => {
    if (onOrdersTab && ordersBadge > 0) {
      void markOrderKindsRead();
    }
  }, [onOrdersTab, ordersBadge, markOrderKindsRead]);

  const items = useMemo(
    () =>
      DEFAULT_NAV_ITEMS.map((item) => {
        if (item.key === "messages") {
          return { ...item, dot: ordersBadge > 0 };
        }
        if (item.key === "notifications") {
          return { ...item, dot: unreadCount > 0 };
        }
        if (item.key === "profile" && account) {
          return { ...item, href: `/dashboard/${account.username}` };
        }
        if (item.key === "create") {
          // M-11: Create opens the two-option chooser (capture / post).
          return { ...item, onSelect: () => setChooserOpen(true) };
        }
        return item;
      }),
    [ordersBadge, unreadCount, account],
  );

  const activeKey = activeKeyFor(pathname, account?.username ?? null);
  // An open chat owns the whole phone screen: no floating tab bar over the
  // composer (pages.md D-7, Chat frames at 390).
  const phoneChat = /^\/dashboard\/messages\/[^/]+/.test(pathname);

  if (status === "loading" || status === "signed_out") {
    return (
      <main
        aria-busy="true"
        className="flex min-h-screen items-center justify-center"
      >
        <Spinner size={28} kind="gradient" />
        <span className="sr-only">Loading…</span>
      </main>
    );
  }

  return (
    <ToastProvider>
      <div className="flex min-h-screen bg-bg">
        {/* Only one rail is displayed per breakpoint, but both are in the
            DOM — landmark labels stay distinct (landmark rules,
            2026-07-21 audit: 2× "Primary"). */}
        <div className="sticky top-0 hidden h-screen shrink-0 md:max-[1263px]:block">
          <NavRail
            activeKey={activeKey}
            items={items}
            ariaLabel="Primary, compact"
          />
        </div>
        <div className="sticky top-0 hidden h-screen shrink-0 min-[1264px]:block">
          <NavRail activeKey={activeKey} items={items} expanded />
        </div>
        {/* id + tabIndex: the SkipLink (root layout) targets #main and
            focus must land programmatically. */}
        <ShellChromeProvider
          value={{
            openCreate: () => setChooserOpen(true),
            unread: unreadCount > 0,
          }}
        >
          <main
            id="main"
            tabIndex={-1}
            className={
              phoneChat ? "min-w-0 flex-1" : "min-w-0 flex-1 pb-24 md:pb-0"
            }
          >
            {children}
          </main>
        </ShellChromeProvider>
        {phoneChat ? null : (
          <PhoneTabBar
            activeKey={
              pathname.startsWith("/dashboard/admin") ? "profile" : activeKey
            }
            messagesDot={ordersBadge > 0}
            profileHref={
              account ? `/dashboard/${account.username}` : "/dashboard/profile"
            }
            avatarUrl={account?.avatar_url ?? null}
            name={account?.display_name ?? "You"}
          />
        )}
        <CreateChooserSheet open={chooserOpen} onOpenChange={setChooserOpen} />
      </div>
    </ToastProvider>
  );
}
