"use client";

// Dashboard shell (pages.md Part B chrome): left NavRail (the 72px icon rail
// from 744px, md, that opens to 244 over the content while hovered or
// focused), the floating phone tab bar below 744px,
// auth guard, the age step for an account that has not answered it, the
// Parent Approval screen alone for a held account (13 to 17, no parent's
// approval yet: nothing else is mounted, so it calls only what the API
// leaves open to it, its notices among them), the
// Messages unread dot (MI-16 — unread order notifications,
// clears on tab visit), the creators (the rail's Create pillar opens the
// Create menu: Story, Look, Reel), and the single <main> landmark every
// screen renders into.
import { useEffect, useMemo, type ComponentType, type ReactNode } from "react";
import dynamic from "next/dynamic";
import { usePathname, useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { useNotifications } from "@/controllers/use-notifications";
import { NavRail, DEFAULT_NAV_ITEMS } from "@/components/ui/NavRail";
import { Spinner } from "@/components/ui/Spinner";
import { AgeStep } from "@/components/parent-consent/AgeStep";
import { ParentHold } from "@/components/parent-consent/ParentHold";
import { waitingForParent } from "@/components/parent-consent/parent-consent-copy";
import { CreatorsProvider } from "@/components/create/CreatorsProvider";
import { PhoneTabBar } from "./PhoneChrome";
import { ToastProvider } from "./toast-context";
import { PARENT_CONSENT_PENDING } from "@/lib/api";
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

/** Create takeovers: full-screen from 744, no rail (the iPad app's rule). */
const TAKEOVER_ROUTES = /^\/dashboard\/(create|live\/go|events\/new)(\/|$)/;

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
      <ToastProvider>
        <CreatorsProvider>
          <ShellGate>{children}</ShellGate>
        </CreatorsProvider>
      </ToastProvider>
    </CapabilitiesProvider>
  );
}

/**
 * A refusal for a held account (an approval the account had not read yet)
 * reads the account again, and the gate moves it to Parent Approval.
 */
function useParentConsentRefusals() {
  const { refreshAccount } = useAuth();
  useEffect(() => {
    const onRefused = () => void refreshAccount();
    window.addEventListener(PARENT_CONSENT_PENDING, onRefused);
    return () => window.removeEventListener(PARENT_CONSENT_PENDING, onRefused);
  }, [refreshAccount]);
}

/** The auth guard, the age step and the hold, before any of the app mounts. */
function ShellGate({ children }: { children: ReactNode }) {
  const { status, account } = useAuth();
  const router = useRouter();
  useParentConsentRefusals();

  // Auth guard: the dashboard is the authenticated app (web-implementation
  // §4) — signed-out visitors land on /signin.
  useEffect(() => {
    if (status === "signed_out") {
      router.replace("/signin");
    }
  }, [status, router]);

  // While the signed-in account is read, the shell keeps its rail on wide
  // screens and the page draws its own loading frame where it has one.
  if (status === "loading") return <ShellLoading />;
  if (status === "signed_out") {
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

  // The age step comes before the app, as on the phone: an account the API
  // has no band for (null; older mocks leave the field out) answers it first.
  if (account && account.age_band === null) {
    return <AgeStep />;
  }

  if (
    account?.age_band === "13_17" &&
    waitingForParent(account.parent_consent)
  ) {
    return <ParentHold />;
  }

  return (
    <FxRatesProvider>
      <ShellFrame>{children}</ShellFrame>
    </FxRatesProvider>
  );
}

/**
 * The pages that draw their own loading frame while the account is read
 * (their views answer an auth status of loading themselves); every other
 * page shows the spinner, centred in the content area.
 */
const LOADING_FRAMES: Record<string, ComponentType> = {
  "/dashboard/create": dynamic(
    () =>
      import("./create/ComposerView").then((m) => ({
        default: m.ComposerLoading,
      })),
    { loading: () => <ContentSpinner /> },
  ),
};

function ContentSpinner() {
  return (
    <div className="flex min-h-screen items-center justify-center">
      <Spinner size={28} kind="gradient" />
      <span className="sr-only">Loading…</span>
    </div>
  );
}

/**
 * The shell while the signed-in account loads: from 744 the rail stays in
 * its slot (no account yet, so no badges and the profile item's default
 * address), and the content area holds the page's loading frame or the
 * spinner; under 744 the screen is the spinner, as before.
 */
function ShellLoading() {
  const pathname = usePathname();
  const reelsOn = useCapability("reels");
  const Frame = LOADING_FRAMES[pathname.replace(/\/$/, "")];
  const items = DEFAULT_NAV_ITEMS.filter(
    (item) => reelsOn || item.key !== "reels",
  );
  return (
    <div className="flex min-h-screen bg-bg">
      <div className="sticky top-0 z-40 hidden h-screen shrink-0 md:block">
        <NavRail
          activeKey={activeKeyFor(pathname, null)}
          items={items}
          hoverExpand
        />
      </div>
      <main
        id="main"
        tabIndex={-1}
        aria-busy="true"
        className="min-w-0 flex-1 pb-24 md:pb-0"
      >
        {Frame ? <Frame /> : <ContentSpinner />}
      </main>
    </div>
  );
}

function ShellFrame({ children }: { children: ReactNode }) {
  const { account } = useAuth();
  const creators = useCreators();
  const pathname = usePathname();
  const { ordersBadge, unreadCount, markOrderKindsRead } = useNotifications();
  const reelsOn = useCapability("reels");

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
  // Reels on a tablet is immersive: its dark ground and a dark rail beside it,
  // in both themes (the iPad app's Reels frame).
  const tablet = useMediaQuery("(min-width: 744px) and (max-width: 1023px)");
  const immersiveRail = tablet && pathname.startsWith("/dashboard/reels");
  // Create takeovers (Post an Outfit, Go Live setup, New Event) carry no rail
  // from 744, as on the iPad app; each has its own close control.
  const takeover = TAKEOVER_ROUTES.test(pathname);

  return (
    <div className="flex min-h-screen bg-bg">
      {/* One rail for tablet and desktop: a 72px slot in flow, the 244px
            panel overlays the content while hovered or focused. */}
      {takeover ? null : (
        <div
          data-theme={immersiveRail ? "dark" : undefined}
          className="sticky top-0 z-40 hidden h-screen shrink-0 md:block"
        >
          <NavRail
            activeKey={activeKey}
            items={items}
            hoverExpand
            hold={creators.menuOpen}
          />
        </div>
      )}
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
