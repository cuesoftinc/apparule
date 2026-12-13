// Discord server size: the home page's Community card (pages.md A8). The public
// invite endpoint answers `approximate_member_count` with no token, so no
// secret is involved. It runs on the server, where the answer is cached for an
// hour (Next's data cache), so a visit never waits on Discord.
//
// Graceful degradation: any failure resolves to null and the card keeps its
// neutral line (accuracy standard: never an invented count). TEST_MODE skips
// the network so CI is deterministic and offline.
import { env } from "@/config/env";

/** How long a fetched count is served before Discord is asked again. */
export const MEMBER_COUNT_REVALIDATE_SECONDS = 3600;

const FETCH_TIMEOUT_MS = 3000;

/** The invite code at the end of a discord.gg link. */
export function inviteCodeOf(inviteUrl: string): string {
  return inviteUrl.replace(/\/+$/, "").split("/").pop() ?? "";
}

export const discordRepo = {
  /** Approximate member count for the invite; null falls back to the neutral line. */
  async memberCount(inviteUrl: string): Promise<number | null> {
    if (env.testMode) return null;
    const code = inviteCodeOf(inviteUrl);
    if (!/^[A-Za-z0-9-]+$/.test(code)) return null;
    try {
      const res = await fetch(
        `https://discord.com/api/v10/invites/${code}?with_counts=true`,
        {
          headers: { Accept: "application/json" },
          signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
          next: { revalidate: MEMBER_COUNT_REVALIDATE_SECONDS },
        },
      );
      if (!res.ok) return null;
      const body = (await res.json()) as {
        approximate_member_count?: unknown;
      };
      const count = body.approximate_member_count;
      return typeof count === "number" && Number.isInteger(count) && count > 0
        ? count
        : null;
    } catch {
      return null;
    }
  },
};
