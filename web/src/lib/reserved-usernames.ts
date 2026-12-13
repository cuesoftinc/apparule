// Usernames no account may take: a profile lives at /dashboard/{username} and
// its public address is /{username}, so a name equal to an app page under
// /dashboard, or to a route or file at the site root, would open that instead.
// The API keeps the same list (api/common/internal/service/usernames.go).
export const RESERVED_USERNAMES: readonly string[] = [
  "_next",
  "admin",
  "ads",
  "api",
  "auth",
  "bookings",
  "cloud",
  "create",
  "dashboard",
  "designer",
  "designers",
  "dev",
  "discover",
  "docs",
  "earnings",
  "events",
  "explore",
  "favicon.ico",
  "fonts",
  "icon.svg",
  "live",
  "llms.txt",
  "manifest.webmanifest",
  "measure",
  "messages",
  "models",
  "notifications",
  "orders",
  "press",
  "wholesale",
  "privacy",
  "profile",
  "reels",
  "review",
  "robots.txt",
  "settings",
  "signin",
  "sitemap.xml",
  "stories",
  "studio",
  "support",
  "tickets",
  "vault",
];

const reserved = new Set(RESERVED_USERNAMES);

export function isReservedUsername(name: string): boolean {
  return reserved.has(name.toLowerCase());
}
