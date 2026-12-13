"use client";

// Discover controller (B2): the explore feed ranked by `near_me`, the shared
// chip row and Filters dialog state (lib/discover-filters), submitted search →
// sectioned results (Designers above Looks) and the recent-searches list
// (local view preference, capped at 5).
import { useCallback, useEffect, useMemo, useState } from "react";
import type { UserSummary } from "@/models";
import type { ExploreFilters } from "@/models/repositories/feed-repo";
import {
  followStore,
  seedFollows,
  setFollow,
  useStoreItems,
  withFollow,
} from "@/lib/optimistic";
import { designerRepo } from "@/models/repositories/designer-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import {
  applyFilters,
  CATEGORY_PARAM,
  DEFAULT_FILTERS,
  wantsProximity,
  type DiscoverFilters,
} from "@/lib/discover-filters";
import { useOnBlockChange } from "./block-events";
import { useFeed } from "./use-feed";
import { useFxRates } from "./use-fx-rates";

const RECENT_KEY = "apparule.explore.recent";
const RECENT_MAX = 5;
const SEARCH_PAUSE_MS = 350;

export type RecentKind = "search" | "designer" | "place";
export interface RecentSearch {
  term: string;
  kind: RecentKind;
}

const CITIES = [
  "lagos",
  "abuja",
  "accra",
  "ibadan",
  "kano",
  "enugu",
  "port harcourt",
  "nairobi",
];

/** A term that names a city reads as a place; everything else is a search. */
export function recentKindOf(term: string): RecentKind {
  const lower = term.toLowerCase();
  return CITIES.some((c) => lower.includes(c)) ? "place" : "search";
}

function readRecent(): RecentSearch[] {
  if (typeof window === "undefined") return [];
  try {
    const raw = window.localStorage.getItem(RECENT_KEY);
    const parsed = raw ? (JSON.parse(raw) as unknown) : [];
    if (!Array.isArray(parsed)) return [];
    return parsed.flatMap((v): RecentSearch[] => {
      if (typeof v === "string") return [{ term: v, kind: recentKindOf(v) }];
      if (
        v &&
        typeof v === "object" &&
        typeof (v as RecentSearch).term === "string"
      ) {
        const kind = (v as RecentSearch).kind;
        return [
          {
            term: (v as RecentSearch).term,
            kind:
              kind === "designer" || kind === "place" || kind === "search"
                ? kind
                : "search",
          },
        ];
      }
      return [];
    });
  } catch {
    return [];
  }
}

/**
 * GET /explore's query: the search, the category chip and the proximity
 * ranking. A search is sent with no category. The price band narrows the
 * loaded grid at the API's rates, as on the phone, so it is never sent with
 * edges of its own (C72).
 */
export function exploreQuery(
  submitted: string | null,
  filters: DiscoverFilters,
): ExploreFilters {
  return {
    q: submitted ?? undefined,
    category:
      submitted === null && filters.category
        ? CATEGORY_PARAM[filters.category]
        : undefined,
    near_me: wantsProximity(filters) || undefined,
  };
}

export function useExplore() {
  const [query, setQuery] = useState("");
  /** Submitted query — swaps the grid for sectioned results. */
  const [submitted, setSubmitted] = useState<string | null>(null);
  const [filters, setFilters] = useState<DiscoverFilters>(DEFAULT_FILTERS);
  // Lazy init: reads localStorage once; hydration-safe because the recent
  // list only renders after a client-side focus interaction.
  const [recent, setRecent] = useState<RecentSearch[]>(readRecent);
  const [storedDesigners, setDesigners] = useState<UserSummary[]>([]);
  const followed = useStoreItems(followStore);
  const designers = useMemo(
    () => storedDesigners.map((d) => withFollow(d, followed)),
    [storedDesigners, followed],
  );
  const [designersLoading, setDesignersLoading] = useState(false);
  // Bumped by the post-block step, so a blocked designer leaves the results.
  const [designersAttempt, setDesignersAttempt] = useState(0);
  useOnBlockChange(() => setDesignersAttempt((n) => n + 1));

  const serverFilters: ExploreFilters = useMemo(
    () => exploreQuery(submitted, filters),
    [submitted, filters],
  );

  const feed = useFeed("explore", serverFilters);
  const rates = useFxRates();

  const posts = useMemo(
    () => applyFilters(feed.posts, filters, { rates }),
    [feed.posts, filters, rates],
  );

  // Designers section of the search-results state. Loading is armed in the
  // submit/clear handlers (react-hooks/set-state-in-effect); the effect only
  // fetches and settles in promise callbacks.
  useEffect(() => {
    if (!submitted) return;
    let cancelled = false;
    designerRepo.search(submitted).then(
      (page) => {
        if (cancelled) return;
        seedFollows(page.items);
        setDesigners(page.items);
        setDesignersLoading(false);
      },
      () => {
        if (!cancelled) setDesignersLoading(false);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [submitted, designersAttempt]);

  const remember = useCallback((term: string, kind: RecentKind) => {
    setRecent((prev) => {
      const next = [
        { term, kind },
        ...prev.filter((r) => r.term !== term),
      ].slice(0, RECENT_MAX);
      try {
        window.localStorage.setItem(RECENT_KEY, JSON.stringify(next));
      } catch {
        // storage unavailable — the list just won't persist
      }
      return next;
    });
  }, []);

  const submit = useCallback(
    (raw?: string) => {
      const q = (raw ?? "").trim();
      setQuery(q);
      if (q.length > 0) remember(q, recentKindOf(q));
      // The same search again keeps the results it shows; clearing them
      // would wait on a fetch no changed key sends.
      if (q === (submitted ?? "")) return;
      setSubmitted(q.length > 0 ? q : null);
      setDesigners([]);
      setDesignersLoading(q.length > 0);
    },
    [remember, submitted],
  );

  // Typing searches after a short pause; Enter and a recent term submit at once.
  useEffect(() => {
    const q = query.trim();
    if (q === (submitted ?? "")) return;
    const id = setTimeout(() => {
      setSubmitted(q.length > 0 ? q : null);
      setDesigners([]);
      setDesignersLoading(q.length > 0);
    }, SEARCH_PAUSE_MS);
    return () => clearTimeout(id);
  }, [query, submitted]);

  /** A designer row opened from the results joins the recent list as a person. */
  const rememberDesigner = useCallback(
    (name: string) => remember(name, "designer"),
    [remember],
  );

  const clearSearch = useCallback(() => {
    setQuery("");
    setSubmitted(null);
    setDesigners([]);
    setDesignersLoading(false);
  }, []);

  /** Optimistic MI-7 morph on a Designers-section row. */
  const toggleDesignerFollow = useCallback(
    (row: UserSummary) =>
      setFollow(
        row.username,
        { viewer_follows: row.viewer_follows },
        !row.viewer_follows,
        (on) =>
          on
            ? postsRepo.follow(row.username)
            : postsRepo.unfollow(row.username),
        () => new Error("follow_failed"),
      ),
    [],
  );

  return {
    ...feed,
    posts,
    query,
    setQuery,
    submitted,
    submit,
    clearSearch,
    recent,
    rememberDesigner,
    filters,
    setFilters,
    designers,
    designersLoading,
    toggleDesignerFollow,
  };
}
