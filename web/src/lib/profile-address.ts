// The public address of a profile, /{username} on this deployment's own host, and where it opens.
import { isReservedUsername } from "@/lib/reserved-usernames";
import { siteHost } from "@/lib/site";

const USERNAME = /^[a-z0-9._]{3,30}$/;

/** Words a visitor types as a site page (about, terms, signup): the address is a 404, never a profile. */
const SITE_WORDS: ReadonlySet<string> = new Set([
  "about",
  "app",
  "blog",
  "careers",
  "contact",
  "cookies",
  "download",
  "faq",
  "help",
  "legal",
  "login",
  "pricing",
  "register",
  "security",
  "signup",
  "status",
  "terms",
]);

/** The address the Settings helper shows, without the scheme: host/username. */
export function profileAddress(username: string, host = siteHost()): string {
  return `${host}/${username}`;
}

/** The host the visitor is on (staging, a preview, a self-host), or null on a dev machine. */
export function liveHost(location: Pick<Location, "host" | "hostname">) {
  return /^(localhost|127\.0\.0\.1|\[::1\])$/.test(location.hostname)
    ? null
    : location.host;
}

/** The username an address segment names, or null for one no account can hold. */
export function profileName(segment: string): string | null {
  let name: string;
  try {
    name = decodeURIComponent(segment).toLowerCase();
  } catch {
    return null;
  }
  return USERNAME.test(name) &&
    !isReservedUsername(name) &&
    !SITE_WORDS.has(name)
    ? name
    : null;
}

/** The profile page an address segment opens, or null: the shared link /u/{username}, which a visitor with no session can read. */
export function profilePath(segment: string): string | null {
  const name = profileName(segment);
  return name ? `/u/${name}` : null;
}
