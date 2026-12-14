// Server-side read of a profile for the /u/{username} link preview (OpenGraph
// and Twitter tags). It asks api/common the way a visitor without a session
// does, so the preview carries only what anyone may read: an account the API
// hides from a stranger (blocked, removed, held) is null, and a private one
// gives its name and picture, never its looks.
import type { PublicProfile } from "@/models";
import { profileName } from "@/lib/profile-address";
import { missingFor, readAsVisitor, type CallerHeaders } from "./visitor-read";

/** The parts of a profile a link preview reads. */
export interface ProfilePreview {
  username: string;
  displayName: string;
  avatarUrl: string | null;
  bio: string;
}

/** The preview fields of either kind of profile, or null when it names nobody. */
function previewOf(profile: PublicProfile | null): ProfilePreview | null {
  const person =
    profile?.kind === "designer"
      ? profile.designer
      : profile?.kind === "user"
        ? profile.account
        : null;
  if (!person?.username) return null;
  return {
    username: person.username,
    displayName: person.display_name?.trim() || person.username,
    avatarUrl: person.avatar_url || null,
    bio: person.bio?.trim() ?? "",
  };
}

export const profilePreviewRepo = {
  /** GET /v1/profiles/{username} as a reader with no session; null for anything but a 200. */
  async get(
    username: string,
    caller: CallerHeaders,
  ): Promise<ProfilePreview | null> {
    const name = profileName(username);
    if (!name) return null;
    return previewOf(
      await readAsVisitor<PublicProfile>(
        `/profiles/${encodeURIComponent(name)}`,
        caller,
      ),
    );
  },

  /** True when the API answers 404 for this name, to a visitor and to the caller: the page is a real 404. */
  async missing(username: string, caller: CallerHeaders): Promise<boolean> {
    const name = profileName(username);
    if (!name) return true;
    return missingFor(`/profiles/${encodeURIComponent(name)}`, caller);
  },
};
