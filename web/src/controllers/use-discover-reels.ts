"use client";

// Discover "Reels" scope: the ranked Reels, matched to the search words in
// the browser, as the phone app does. Reads only while the scope is open, a
// page at a time as the end of the results scrolls in.
import type { Reel } from "@/models";
import { reelsRepo } from "@/models/repositories/reels-repo";
import { reelMatches } from "@/lib/discover-scopes";
import { usePagedList } from "./use-paged-list";

const PAGE = 20;

export function useDiscoverReels(query: string, enabled: boolean) {
  const list = usePagedList<Reel>({
    key: "discover-reels",
    enabled,
    fetchPage: (cursor) => reelsRepo.list("reels", cursor ?? null, PAGE),
  });
  return {
    reels: list.items.filter((r) => reelMatches(r, query)),
    loading: enabled && list.loading,
    error: list.error,
    retry: list.reload,
    more: list,
  };
}
