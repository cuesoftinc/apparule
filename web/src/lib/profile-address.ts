// The public address of a profile, /{username} on this deployment's own host, and where it opens.
import { isReservedUsername } from "@/lib/reserved-usernames";
import { siteHost } from "@/lib/site";

const USERNAME = /^[a-z0-9._]{3,30}$/;

/** The address the Settings helper shows, without the scheme: host/username. */
export function profileAddress(username: string): string {
  return `${siteHost()}/${username}`;
}

/** The username an address segment names, or null for one no account can hold. */
export function profileName(segment: string): string | null {
  let name: string;
  try {
    name = decodeURIComponent(segment).toLowerCase();
  } catch {
    return null;
  }
  return USERNAME.test(name) && !isReservedUsername(name) ? name : null;
}

/** The profile page an address segment opens, or null. */
export function profilePath(segment: string): string | null {
  const name = profileName(segment);
  return name ? `/dashboard/${name}` : null;
}
