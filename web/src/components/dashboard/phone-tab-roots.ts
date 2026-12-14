// The phone tab bar shows only on the five tab roots (Home, Discover,
// Measure, Reels and your own profile); every page opened from them is an
// internal page and draws no bar, as on the phone app. Every dashboard page
// is listed here; phone-tab-roots.test.ts fails when a page is missing.

/** How a dashboard page treats the phone tab bar. */
export type PhoneChrome = "root" | "internal" | "own-profile";

/** Every page under app/dashboard, by its route pattern. */
export const DASHBOARD_PAGE_CHROME: Readonly<Record<string, PhoneChrome>> = {
  "/dashboard": "root",
  "/dashboard/explore": "root",
  // Redirects to Explore.
  "/dashboard/discover": "root",
  "/dashboard/measure": "root",
  "/dashboard/reels": "root",
  // Redirects to the signed-in account's own profile.
  "/dashboard/profile": "root",
  // Your own profile is the You tab; another account's is internal.
  "/dashboard/[username]": "own-profile",
  "/dashboard/admin/disputes": "internal",
  "/dashboard/admin/instance-requests": "internal",
  "/dashboard/admin/moderation": "internal",
  "/dashboard/admin/money": "internal",
  "/dashboard/admin/shipping": "internal",
  "/dashboard/admin/verifications": "internal",
  "/dashboard/ads": "internal",
  "/dashboard/ads/[id]": "internal",
  "/dashboard/ads/[id]/budget": "internal",
  "/dashboard/ads/[id]/end": "internal",
  "/dashboard/ads/[id]/pay": "internal",
  "/dashboard/ads/[id]/review": "internal",
  "/dashboard/ads/boost": "internal",
  "/dashboard/ads/new": "internal",
  "/dashboard/ads/new/audience": "internal",
  "/dashboard/ads/new/budget": "internal",
  "/dashboard/ads/new/creative": "internal",
  "/dashboard/ads/new/review": "internal",
  "/dashboard/ads/receipts": "internal",
  "/dashboard/bookings": "internal",
  "/dashboard/cloud": "internal",
  "/dashboard/create": "internal",
  "/dashboard/designer/onboarding": "internal",
  "/dashboard/designer/studio": "internal",
  "/dashboard/designers/[username]/press-kit": "internal",
  "/dashboard/designers/[username]/wholesale": "internal",
  "/dashboard/earnings": "internal",
  "/dashboard/events": "internal",
  "/dashboard/events/[id]": "internal",
  "/dashboard/events/[id]/attendees": "internal",
  "/dashboard/events/[id]/edit": "internal",
  "/dashboard/events/[id]/invites": "internal",
  "/dashboard/events/[id]/press": "internal",
  "/dashboard/events/[id]/press-kit": "internal",
  "/dashboard/events/[id]/tickets": "internal",
  "/dashboard/events/invites": "internal",
  "/dashboard/events/mine": "internal",
  "/dashboard/events/new": "internal",
  "/dashboard/fashion-weeks": "internal",
  "/dashboard/fashion-weeks/[slug]": "internal",
  "/dashboard/live": "internal",
  "/dashboard/live/[id]": "internal",
  "/dashboard/live/go": "internal",
  "/dashboard/live/go/[id]": "internal",
  "/dashboard/live/go/[id]/summary": "internal",
  "/dashboard/messages": "internal",
  "/dashboard/messages/[id]": "internal",
  "/dashboard/models": "internal",
  "/dashboard/models/[username]": "internal",
  "/dashboard/models/edit": "internal",
  "/dashboard/notifications": "internal",
  "/dashboard/orders": "internal",
  "/dashboard/orders/[id]": "internal",
  "/dashboard/orders/[id]/details": "internal",
  "/dashboard/orders/[id]/dispute": "internal",
  "/dashboard/orders/[id]/thread": "internal",
  "/dashboard/press/replays": "internal",
  "/dashboard/review/[id]": "internal",
  "/dashboard/settings": "internal",
  "/dashboard/settings/account": "internal",
  "/dashboard/settings/account/delete": "internal",
  "/dashboard/settings/appearance": "internal",
  "/dashboard/settings/body": "internal",
  "/dashboard/settings/buyer": "internal",
  "/dashboard/settings/designer": "internal",
  "/dashboard/settings/help": "internal",
  "/dashboard/settings/inquiries": "internal",
  "/dashboard/settings/location": "internal",
  "/dashboard/settings/measurement-sharing": "internal",
  "/dashboard/settings/notifications": "internal",
  "/dashboard/settings/parent-approval": "internal",
  "/dashboard/settings/payout": "internal",
  "/dashboard/settings/press": "internal",
  "/dashboard/settings/press-kit": "internal",
  "/dashboard/settings/privacy": "internal",
  "/dashboard/settings/profile": "internal",
  "/dashboard/settings/roles": "internal",
  "/dashboard/settings/shop": "internal",
  "/dashboard/settings/wholesale": "internal",
  "/dashboard/studio": "internal",
  "/dashboard/studio/clients": "internal",
  "/dashboard/studio/clients/[id]": "internal",
  "/dashboard/tickets": "internal",
  "/dashboard/try-on/[postId]": "internal",
  "/dashboard/vault": "internal",
  "/dashboard/wholesale": "internal",
  "/dashboard/wholesale/orders/[id]": "internal",
  "/dashboard/wholesale/samples/[id]": "internal",
};

/** The route pattern a dashboard path lands on, static segments first. */
export function dashboardPatternOf(pathname: string): string | null {
  const parts = pathname.split("/").filter(Boolean);
  let best: { pattern: string; score: string } | null = null;
  for (const pattern of Object.keys(DASHBOARD_PAGE_CHROME)) {
    const segs = pattern.split("/").filter(Boolean);
    if (segs.length !== parts.length) continue;
    if (!segs.every((seg, i) => seg.startsWith("[") || seg === parts[i])) {
      continue;
    }
    const score = segs.map((seg) => (seg.startsWith("[") ? "1" : "0")).join("");
    if (!best || score < best.score) best = { pattern, score };
  }
  return best?.pattern ?? null;
}

/** Whether the phone tab bar shows on [pathname]: only on a tab root. */
export function isPhoneTabRoot(
  pathname: string,
  ownUsername: string | null,
): boolean {
  const path =
    pathname.length > 1 && pathname.endsWith("/")
      ? pathname.slice(0, -1)
      : pathname;
  const pattern = dashboardPatternOf(path);
  if (pattern === null) return false;
  const chrome = DASHBOARD_PAGE_CHROME[pattern];
  if (chrome === "own-profile") {
    return ownUsername !== null && path === `/dashboard/${ownUsername}`;
  }
  return chrome === "root";
}
