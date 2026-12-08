"use client";

// Dashboard shell (pages.md Part B chrome): left NavRail (the 72px icon rail
// from 744px, md, that opens to 244 over the content while hovered or
// focused), the floating phone tab bar below 744px,
// auth guard, the Messages unread dot (MI-16 — unread order notifications,
// clears on tab visit), the creators (the rail's Create pillar opens the
// Create menu: Story, Look, Reel), and the single <main> landmark every
// screen renders into.
import { useEffect, useMemo, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { useNotifications } from "@/controllers/use-notifications";
import { NavRail, DEFAULT_NAV_ITEMS } from "@/components/ui/NavRail";
import { Spinner } from "@/components/ui/Spinner";
import { CreatorsProvider } from "@/components/create/CreatorsProvider";
import { PhoneTabBar } from "./PhoneChrome";
import { ToastProvider } from "./toast-context";
import { ShellChromeProvider } from "./shell-chrome";
import { useCreators } from "@/components/create/CreatorsProvider";
import {
  CapabilitiesProvider,
  useCapability,
} from "@/controllers/use-capabilities";
import { FxRatesProvider } from "@/controllers/use-fx-rates";

/** The pressed control: an element, or the click event a plain onClick passes. */
function anchorOf(pressed: unknown): HTMLElement | null {
  if (pressed instanceof HTMLElement) return pressed;
  const target = (pressed as { currentTarget?: unknown } | null)?.currentTarget;
  return target instanceof HTMLElement ? target : null;
}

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
  return (
    <CapabilitiesProvider>
      <FxRatesProvider>
        <ToastProvider>
          <CreatorsProvider>
            <ShellFrame>{children}</ShellFrame>
          </CreatorsProvider>
        </ToastProvider>
      </FxRatesProvider>
    </CapabilitiesProvider>
  );
}

function ShellFrame({ children }: { children: ReactNode }) {
  const { status, account } = useAuth();
  const creators = useCreators();
  const router = useRouter();
  const pathname = usePathname();
  const { ordersBadge, unreadCount, markOrderKindsRead } = useNotifications();
  const reelsOn = useCapability("reels");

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
      DEFAULT_NAV_ITEMS.filter((item) => reelsOn || item.key !== "reels").map(
        (item) => {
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
            // Create opens its menu beside the pressed control.
            return {
              ...item,
              onSelect: (anchor: HTMLElement) => creators.openMenu(anchor),
            };
          }
          return item;
        },
      ),
    [ordersBadge, unreadCount, account, creators, reelsOn],
  );

  const activeKey = creators.menuOpen
    ? "create"
    : activeKeyFor(pathname, account?.username ?? null);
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
    <div className="flex min-h-screen bg-bg">
      {/* One rail for tablet and desktop: a 72px slot in flow, the 244px
            panel overlays the content while hovered or focused. */}
      <div className="sticky top-0 z-40 hidden h-screen shrink-0 md:block">
        <NavRail
          activeKey={activeKey}
          items={items}
          hoverExpand
          hold={creators.menuOpen}
        />
      </div>
      {/* id + tabIndex: the SkipLink (root layout) targets #main and
            focus must land programmatically. */}
      <ShellChromeProvider
        value={{
          openCreate: (anchor) => creators.openMenu(anchorOf(anchor)),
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
          hiddenKeys={reelsOn ? [] : ["reels"]}
          profileHref={
            account ? `/dashboard/${account.username}` : "/dashboard/profile"
          }
          avatarUrl={account?.avatar_url ?? null}
          name={account?.display_name ?? "You"}
        />
      )}
    </div>
  );
}
