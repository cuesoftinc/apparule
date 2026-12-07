// Usernames no account may take: a profile lives at /dashboard/{username}, so
// a name equal to an app page under /dashboard would open that page instead.
// The API keeps the same list (api/common/internal/service/usernames.go).
export const RESERVED_USERNAMES: readonly string[] = [
  "admin",
  "ads",
  "create",
  "designer",
  "earnings",
  "events",
  "explore",
  "live",
  "messages",
  "notifications",
  "orders",
  "profile",
  "reels",
  "review",
  "settings",
  "vault",
];

const reserved = new Set(RESERVED_USERNAMES);

export function isReservedUsername(name: string): boolean {
  return reserved.has(name.toLowerCase());
}
