"use client";

// The new-campaign draft (AD7 to AD10): what the four steps collect, kept in
// the session so a reload mid-flow keeps the answers, and the rate card that
// every step reads (it is also the access probe: a 403 means no ads here).
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { useAuth } from "@/auth/AuthContext";
import { inputToMinor } from "@/lib/format";
import { adsRepo } from "@/models/repositories/ads-repo";
import type {
  AdAudienceKind,
  AdCampaign,
  AdCampaignInput,
  AdCta,
  AdEstimate,
  AdPlacement,
  AdRateCard,
} from "@/models/entities/ads";
import { classifyAdsError, loadRateCard, type AdsLoad } from "./use-ads";
import { useViewerCurrency } from "./use-viewer-currency";

export const AGE_RANGES = [
  { value: "18-24", label: "18 to 24", min: 18, max: 24 },
  { value: "25-34", label: "25 to 34", min: 25, max: 34 },
  { value: "35-44", label: "35 to 44", min: 35, max: 44 },
  { value: "18-45", label: "18 to 45", min: 18, max: 45 },
  { value: "45-99", label: "45 and over", min: 45, max: 99 },
] as const;

export const STYLE_TAGS = [
  "Ankara",
  "Aso Oke",
  "Bridal",
  "Menswear",
  "Lace",
  "Streetwear",
];

export const COUNTRIES = [
  { value: "NG", label: "Nigeria" },
  { value: "GH", label: "Ghana" },
  { value: "GB", label: "United Kingdom" },
  { value: "US", label: "United States" },
];

export interface AdDraft {
  creativeKind: "feed" | "story";
  postId: string | null;
  mediaId: string | null;
  mediaUrl: string | null;
  postTitle: string;
  headline: string;
  cta: AdCta;
  audienceKind: AdAudienceKind;
  styleTags: string[];
  country: string;
  ageRange: string;
  currency: string;
  /** Major units as typed ("12500"); empty until the person types. */
  budgetText: string;
  /** UTC calendar days, YYYY-MM-DD. */
  startDate: string;
  endDate: string;
  /** UTC wall clock, HH:MM. */
  startTime: string;
  /** The saved draft campaign, once the person has submitted once. */
  campaignId: string | null;
}

const DAY = 86_400_000;

const isoDay = (ms: number) => new Date(ms).toISOString().slice(0, 10);

/** The regions of an audience: the chosen country, or everywhere when none is. */
export function regionsOf(draft: AdDraft): { country: string }[] {
  return draft.country ? [{ country: draft.country }] : [];
}

/**
 * A fresh draft: the audience in the account's own country when ads target
 * it, and the viewer's own currency (C72); neither is assumed otherwise.
 */
export function defaultDraft(
  country: string | null | undefined,
  currency: string | null = null,
): AdDraft {
  const start = Date.now() + 4 * DAY;
  return {
    creativeKind: "feed",
    postId: null,
    mediaId: null,
    mediaUrl: null,
    postTitle: "",
    headline: "",
    cta: "view_look",
    audienceKind: "interests",
    styleTags: [],
    country:
      country && COUNTRIES.some((c) => c.value === country) ? country : "",
    ageRange: "18-45",
    currency: currency ?? "",
    budgetText: "",
    startDate: isoDay(start),
    endDate: isoDay(start + 7 * DAY),
    startTime: "09:00",
    campaignId: null,
  };
}

const STORAGE_KEY = "apparule.ads.draft";

function readStored(): AdDraft | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = window.sessionStorage.getItem(STORAGE_KEY);
    return raw ? (JSON.parse(raw) as AdDraft) : null;
  } catch {
    return null;
  }
}

export function clearStoredDraft() {
  try {
    window.sessionStorage.removeItem(STORAGE_KEY);
  } catch {
    // session storage is not available; nothing to clear
  }
}

export function startsAtIso(draft: AdDraft): string {
  return new Date(`${draft.startDate}T${draft.startTime}:00Z`).toISOString();
}

export function endsAtIso(draft: AdDraft): string {
  return new Date(`${draft.endDate}T${draft.startTime}:00Z`).toISOString();
}

export function budgetMinor(draft: AdDraft): number | null {
  return inputToMinor(draft.budgetText, draft.currency);
}

export function placementsOf(draft: AdDraft): AdPlacement[] {
  return draft.creativeKind === "story" ? ["story"] : ["feed"];
}

export function campaignInput(draft: AdDraft): AdCampaignInput | null {
  const budget = budgetMinor(draft);
  if (budget === null || (!draft.postId && !draft.mediaId)) return null;
  const range = AGE_RANGES.find((a) => a.value === draft.ageRange);
  const interests = draft.audienceKind === "interests";
  return {
    name: draft.headline.trim() || draft.postTitle || "New campaign",
    creative:
      draft.creativeKind === "story"
        ? {
            kind: "story_ad",
            media_id: draft.mediaId ?? draft.postId ?? undefined,
            headline: draft.headline.trim(),
            cta: draft.cta,
          }
        : {
            kind: "promoted_post",
            post_id: draft.postId ?? undefined,
            headline: draft.headline.trim(),
            cta: draft.cta,
          },
    placements: placementsOf(draft),
    audience: {
      kind: draft.audienceKind,
      regions: regionsOf(draft),
      ...(interests ? { style_tags: draft.styleTags } : {}),
      ...(range ? { age_range: { min: range.min, max: range.max } } : {}),
    },
    currency: draft.currency,
    budget_minor: budget,
    starts_at: startsAtIso(draft),
    ends_at: endsAtIso(draft),
  };
}

/** A copied campaign prefills the draft (Copy to New Campaign). */
export function draftFromCampaign(
  campaign: AdCampaign,
  base: AdDraft,
): AdDraft {
  const story = campaign.creative.kind === "story_ad";
  const range = AGE_RANGES.find(
    (a) =>
      a.min === campaign.audience.age_range?.min &&
      a.max === campaign.audience.age_range?.max,
  );
  return {
    ...base,
    creativeKind: story ? "story" : "feed",
    postId: campaign.creative.post_id ?? null,
    mediaId: campaign.creative.media_id ?? null,
    mediaUrl: campaign.creative.media_url ?? null,
    postTitle: campaign.name,
    headline: campaign.creative.headline ?? campaign.name,
    cta: campaign.creative.cta ?? "view_look",
    audienceKind: campaign.audience.kind,
    styleTags: campaign.audience.style_tags ?? [],
    country: campaign.audience.regions?.[0]?.country ?? base.country,
    ageRange: range?.value ?? base.ageRange,
    currency: campaign.currency,
    budgetText: String(campaign.budget_minor / 100),
  };
}

interface DraftContextValue {
  draft: AdDraft;
  update: (patch: Partial<AdDraft>) => void;
  replace: (next: AdDraft) => void;
  reset: () => void;
  rate: AdsLoad<AdRateCard>;
  reloadRate: () => void;
}

const DraftContext = createContext<DraftContextValue | null>(null);

export function useAdDraft(): DraftContextValue {
  const ctx = useContext(DraftContext);
  if (!ctx) throw new Error("useAdDraft needs <AdDraftProvider>");
  return ctx;
}

export function AdDraftProvider({ children }: { children: ReactNode }) {
  const { account } = useAuth();
  const country = account?.profile_location?.country;
  const viewer = useViewerCurrency();
  // Children mount after the shell has signed the person in, so the browser
  // storage is readable on the first render.
  const [draft, setDraft] = useState<AdDraft>(
    () => readStored() ?? defaultDraft(country, viewer),
  );
  const [rate, setRate] = useState<AdsLoad<AdRateCard>>({ status: "loading" });
  const token = useRef(0);

  // A reset clears the storage and the next write is skipped, so a draft that
  // has been submitted is never written back.
  const skipPersist = useRef(false);

  useEffect(() => {
    if (skipPersist.current) {
      skipPersist.current = false;
      return;
    }
    try {
      window.sessionStorage.setItem(STORAGE_KEY, JSON.stringify(draft));
    } catch {
      // storage full or blocked: the draft lives in memory only
    }
  }, [draft]);

  // The rate card is per currency; the list of currencies comes with each.
  const currency = draft.currency;
  const fetchRate = useCallback(() => {
    const mine = (token.current += 1);
    loadRateCard(currency || null).then(
      (data) => {
        if (mine !== token.current) return;
        setRate({ status: "ready", data });
        // The viewer's currency is not sold: the card names none, or the
        // currency ads fell back to.
        if (data.currency !== currency) {
          setDraft((d) => ({ ...d, currency: data.currency, budgetText: "" }));
        }
      },
      (error: unknown) => {
        if (mine === token.current) setRate(classifyAdsError(error));
      },
    );
  }, [currency]);

  useEffect(() => {
    fetchRate();
    return () => {
      token.current += 1;
    };
  }, [fetchRate]);

  const reloadRate = useCallback(() => {
    setRate({ status: "loading" });
    fetchRate();
  }, [fetchRate]);

  const update = useCallback(
    (patch: Partial<AdDraft>) => setDraft((d) => ({ ...d, ...patch })),
    [],
  );
  const replace = useCallback((next: AdDraft) => setDraft(next), []);
  const reset = useCallback(() => {
    clearStoredDraft();
    skipPersist.current = true;
    setDraft(defaultDraft(country, viewer));
  }, [country, viewer]);

  const value = useMemo(
    () => ({ draft, update, replace, reset, rate, reloadRate }),
    [draft, update, replace, reset, rate, reloadRate],
  );
  return (
    <DraftContext.Provider value={value}>{children}</DraftContext.Provider>
  );
}

export type EstimateState =
  | { status: "idle" }
  | { status: "loading" }
  | { status: "ready"; estimate: AdEstimate }
  | { status: "too_low"; minBudgetMinor: number }
  | { status: "error" };

/**
 * The estimate for the draft as it stands, refreshed 250 ms after the last
 * change. A budget under the minimum answers "too_low" with the minimum.
 */
export function useAdEstimate(
  draft: AdDraft,
  options: { needBudget: boolean },
): { state: EstimateState; retry: () => void } {
  const budget = budgetMinor(draft);
  const [state, setState] = useState<EstimateState>({ status: "idle" });
  const [attempt, setAttempt] = useState(0);
  const key = useMemo(
    () =>
      JSON.stringify([
        draft.creativeKind,
        draft.audienceKind,
        draft.styleTags,
        draft.country,
        draft.currency,
        options.needBudget ? budget : "any",
        draft.startDate,
        draft.endDate,
        draft.startTime,
        attempt,
      ]),
    [draft, options.needBudget, budget, attempt],
  );

  useEffect(() => {
    let live = true;
    const timer = setTimeout(() => {
      // An estimate is priced: none until a currency is known or picked.
      if (!draft.currency) {
        setState({ status: "idle" });
        return;
      }
      const range = AGE_RANGES.find((a) => a.value === draft.ageRange);
      adsRepo
        .estimate({
          placements: placementsOf(draft),
          audience: {
            kind: draft.audienceKind,
            regions: regionsOf(draft),
            ...(draft.audienceKind === "interests"
              ? { style_tags: draft.styleTags }
              : {}),
            ...(range ? { age_range: { min: range.min, max: range.max } } : {}),
          },
          budget_minor: budget ?? 0,
          currency: draft.currency,
          starts_at: startsAtIso(draft),
          ends_at: endsAtIso(draft),
        })
        .then(
          (estimate) => {
            if (live) setState({ status: "ready", estimate });
          },
          (error: unknown) => {
            if (!live) return;
            const min = (error as { details?: { min_budget_minor?: number } })
              .details?.min_budget_minor;
            const code = (error as { code?: string }).code;
            if (code === "budget_too_low" && typeof min === "number") {
              setState({ status: "too_low", minBudgetMinor: min });
            } else {
              setState({ status: "error" });
            }
          },
        );
    }, 250);
    return () => {
      live = false;
      clearTimeout(timer);
    };
    // `key` carries every input the request reads.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);

  const retry = useCallback(() => {
    setState({ status: "loading" });
    setAttempt((n) => n + 1);
  }, []);

  return { state, retry };
}
