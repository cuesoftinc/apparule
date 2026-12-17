// The addresses a crawler may list (GET /v1/public/index): usernames, looks, Reels and events anyone may open, read
// server-side with no session for the sitemap. Any failure is an empty index, never a broken sitemap.
import { env, serverEnv } from "@/config/env";

export interface IndexEntry {
  key: string;
  kind?: string;
  at: string;
}

export interface PublicIndex {
  profiles: IndexEntry[];
  posts: IndexEntry[];
  events: IndexEntry[];
}

const EMPTY: PublicIndex = { profiles: [], posts: [], events: [] };
const TIMEOUT_MS = 8000;

const list = (value: unknown): IndexEntry[] =>
  Array.isArray(value)
    ? value.filter(
        (e): e is IndexEntry =>
          typeof e?.key === "string" && typeof e?.at === "string",
      )
    : [];

export const publicIndexRepo = {
  async get(): Promise<PublicIndex> {
    if (env.testMode) return EMPTY;
    const { apiUrl } = serverEnv();
    if (!apiUrl) return EMPTY;
    try {
      const res = await fetch(`${apiUrl}/api/v1/public/index`, {
        next: { revalidate: 900 },
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      if (!res.ok) return EMPTY;
      const body = (await res.json()) as Record<string, unknown>;
      return {
        profiles: list(body.profiles),
        posts: list(body.posts),
        events: list(body.events),
      };
    } catch {
      return EMPTY;
    }
  },
};
