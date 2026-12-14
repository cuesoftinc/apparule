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
import { useNotifications } from "@/controllers/use-notifications";
import { NavRail, DEFAULT_NAV_ITEMS } from "@/components/ui/NavRail";
import { Skeleton } from "@/components/ui/Skeleton";
import { SplashGround } from "@/components/ui/SplashGround";
import { AgeStep } from "@/components/parent-consent/AgeStep";
import { BodyStep } from "@/components/body-choice/BodyStep";
import { useBodyStepPending } from "@/lib/body-step";
import { ParentHold } from "@/components/parent-consent/ParentHold";
import { waitingForParent } from "@/components/parent-consent/parent-consent-copy";
import { CreatorsProvider } from "@/components/create/CreatorsProvider";
import { TabBar } from "@/components/ui/TabBar";
import { phoneTabItems } from "./PhoneChrome";
import { SessionExpiryGuard } from "./SessionExpiryGuard";
import { takeSignInLocation } from "@/lib/session-expiry";
import { ToastProvider } from "./toast-context";
import { PARENT_CONSENT_PENDING } from "@/lib/api";
import { ShellChromeProvider } from "./shell-chrome";
import { useCreators } from "@/components/create/CreatorsProvider";
import {
  CapabilitiesProvider,
  useCapability,
} from "@/controllers/use-capabilities";
import { FxRatesProvider } from "@/controllers/use-fx-rates";
import { useT } from "@/i18n/I18nProvider";
import { freshImport } from "@/lib/fresh-import";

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
    pathname.startsWith("/dashboard/tickets") ||
    pathname.startsWith("/dashboard/models") ||
    pathname.startsWith("/dashboard/bookings") ||
    pathname.startsWith("/dashboard/fashion-weeks")
  ) {
    return "explore";
  }
  if (pathname.startsWith("/dashboard/reels")) return "reels";
  if (pathname.startsWith("/dashboard/messages")) return "messages";
  if (pathname.startsWith("/dashboard/notifications")) return "notifications";
  if (pathname.startsWith("/dashboard/create")) return "create";
  if (
    pathname.startsWith("/dashboard/vault") ||
    pathname.startsWith("/dashboard/measure")
  )
    return "measure";
  if (
    pathname.startsWith("/dashboard/orders") ||
    pathname.startsWith("/dashboard/settings") ||
    pathname.startsWith("/dashboard/earnings") ||
    pathname.startsWith("/dashboard/designer") ||
    pathname.startsWith("/dashboard/studio") ||
    pathname.startsWith("/dashboard/admin")
  ) {
    return "profile";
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
          <SessionExpiryGuard />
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
  const t = useT();
  const { status, account } = useAuth();
  const router = useRouter();
  useParentConsentRefusals();
  const bodyStepPending = useBodyStepPending(account);

  // Auth guard: the dashboard is the authenticated app (web-implementation
  // §4) — signed-out visitors land on /signin.
  useEffect(() => {
    if (status === "signed_out") {
      router.replace(takeSignInLocation());
    }
  }, [status, router]);

  // While the signed-in account is read, the shell keeps its rail on wide
  // screens and the page draws its own loading frame where it has one.
  if (status === "loading") return <ShellLoading />;
  if (status === "signed_out") {
    return (
      <main aria-busy="true" className="flex min-h-screen flex-col">
        <SplashGround label={t("Loading…")} />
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

  // The body question follows the age step for an adult account (R118).
  if (bodyStepPending) {
    return <BodyStep />;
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
 * page shows a content skeleton.
 */
const LOADING_FRAMES: Record<string, ComponentType> = {
  "/dashboard/create": dynamic(
    () =>
      freshImport(() => import("./create/ComposerView")).then((m) => ({
        default: m.ComposerLoading,
      })),
    { loading: () => <ContentSkeleton /> },
  ),
};

/** The content area while the account is read: a title line over the 630 px post column, as the feed and detail pages sit. */
function ContentSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      className="mx-auto flex min-h-screen w-full max-w-[630px] flex-col gap-4 px-page pt-6"
    >
      <Skeleton kind="line" className="h-6 w-40 rounded-pill" />
      <Skeleton kind="card" />
      <span className="sr-only">{t("Loading…")}</span>
    </div>
  );
}

/**
 * The shell while the signed-in account loads: from 744 the rail stays in
 * its slot (no account yet, so no badges and the profile item's default
 * address), and the content area holds the page's loading frame or the
 * content skeleton; under 744 the screen is the content skeleton alone.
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
        className="min-w-0 flex-1 pb-bar-inset"
      >
        {Frame ? <Frame /> : <ContentSkeleton />}
      </main>
    </div>
  );
}

function ShellFrame({ children }: { children: ReactNode }) {
  const { account } = useAuth();
  const creators = useCreators();
  const pathname = usePathname();
  const { ordersBadge, unreadCount, markOrderKindsRead } = useNotifications({
    deferLoad: true,
  });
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
          messagesUnread: ordersBadge > 0,
        }}
      >
        <main id="main" tabIndex={-1} className="min-w-0 flex-1 pb-bar-inset">
          {children}
        </main>
      </ShellChromeProvider>
      {phoneChat ? null : (
        <TabBar
          dock
          className="md:hidden"
          items={phoneTabItems({
            reels: reelsOn,
            profileHref: account
              ? `/dashboard/${account.username}`
              : "/dashboard/profile",
            avatarUrl: account?.avatar_url ?? null,
            name: account?.display_name ?? "You",
          })}
          activeKey={
            pathname.startsWith("/dashboard/admin") ? "profile" : activeKey
          }
        />
      )}
    </div>
  );
}
