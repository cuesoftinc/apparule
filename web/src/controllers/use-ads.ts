"use client";

// Ads controllers (flows/ads.md): the manager's campaigns and their totals,
// one campaign with its report, the receipts. Views never fetch; each hook
// owns its load state and the mutations that change it.
import { useCallback, useEffect, useRef, useState } from "react";
import { env } from "@/config/env";
import { ApiError } from "@/lib/api";
import { openCheckout } from "@/lib/paystack";
import { adsRepo } from "@/models/repositories/ads-repo";
import { profilesRepo } from "@/models/repositories/profiles-repo";
import type { Post } from "@/models/entities/post";
import type {
  AdCampaign,
  AdRateCard,
  AdReceipt,
  AdReport,
} from "@/models/entities/ads";

export type AdsDenied = "designer_required" | "minor";

export type AdsLoad<T> =
  | { status: "loading" }
  | { status: "ready"; data: T }
  | { status: "error"; offline: boolean }
  | { status: "denied"; reason: AdsDenied | "not_found" };

/** Sorts a failure into the state a screen draws. */
export function classifyAdsError(error: unknown): AdsLoad<never> {
  if (error instanceof ApiError) {
    if (error.status === 403) {
      const reason = error.details?.reason;
      return {
        status: "denied",
        reason: reason === "minor" ? "minor" : "designer_required",
      };
    }
    if (error.status === 404) return { status: "denied", reason: "not_found" };
    return { status: "error", offline: false };
  }
  return { status: "error", offline: true };
}

/**
 * The rate card in `currency`. When ads are not sold in it, or no currency is
 * known, the server's card with no currency, listing the ones to pick (none
 * is assumed). A currency the person picked is asked for as is.
 */
export async function loadRateCard(
  currency: string | null,
  { picked = false }: { picked?: boolean } = {},
): Promise<AdRateCard> {
  if (!currency) return adsRepo.rateCard();
  try {
    return await adsRepo.rateCard(currency);
  } catch (error) {
    const unsupported =
      error instanceof ApiError && error.code === "currency_unsupported";
    if (picked || !unsupported) throw error;
    return adsRepo.rateCard();
  }
}

export interface AdsStats {
  reached: number;
  clicks: number;
  active: number;
}

export interface ManagerData {
  campaigns: AdCampaign[];
  stats: AdsStats;
}

async function loadAll(): Promise<AdCampaign[]> {
  const all: AdCampaign[] = [];
  let cursor: string | null = null;
  for (let page = 0; page < 5; page += 1) {
    const res = await adsRepo.campaigns(undefined, cursor);
    all.push(...res.items);
    cursor = res.next_cursor;
    if (!cursor) break;
  }
  return all;
}

async function loadManager(): Promise<ManagerData> {
  const campaigns = await loadAll();
  const reports = await Promise.all(
    campaigns.map((c) =>
      adsRepo.report(c.id).catch(() => null as AdReport | null),
    ),
  );
  return {
    campaigns,
    stats: {
      reached: reports.reduce((n, r) => n + (r?.totals.reach ?? 0), 0),
      clicks: reports.reduce((n, r) => n + (r?.totals.clicks ?? 0), 0),
      active: campaigns.filter((c) => c.status === "active").length,
    },
  };
}

async function loadReceipts(): Promise<AdReceipt[]> {
  const all: AdReceipt[] = [];
  let cursor: string | null = null;
  for (let page = 0; page < 5; page += 1) {
    const res = await adsRepo.receipts(cursor);
    all.push(...res.items);
    cursor = res.next_cursor;
    if (!cursor) break;
  }
  return all;
}

/**
 * One load with its states. The first load starts from "loading" without a
 * state write in the effect; `reload` (Try Again) puts the screen back to
 * loading first. A screen showing a different record remounts with a key.
 */
function useAdsResource<T>(fetcher: () => Promise<T>) {
  const [state, setState] = useState<AdsLoad<T>>({ status: "loading" });
  const token = useRef(0);

  const run = useCallback(() => {
    const mine = (token.current += 1);
    fetcher().then(
      (data) => {
        if (mine === token.current) setState({ status: "ready", data });
      },
      (error: unknown) => {
        if (mine === token.current) setState(classifyAdsError(error));
      },
    );
  }, [fetcher]);

  useEffect(() => {
    run();
    return () => {
      token.current += 1;
    };
  }, [run]);

  const reload = useCallback(() => {
    setState({ status: "loading" });
    run();
  }, [run]);

  return { state, setState, reload };
}

/** The ads manager: every campaign and the last-30-days totals. */
export function useAdCampaigns() {
  const { state, setState, reload } = useAdsResource(loadManager);

  /** A campaign changed on its detail: the list and the totals follow. */
  const replaceCampaign = useCallback(
    (next: AdCampaign) =>
      setState((prev) => {
        if (prev.status !== "ready") return prev;
        const campaigns = prev.data.campaigns.map((c) =>
          c.id === next.id ? next : c,
        );
        return {
          status: "ready",
          data: {
            campaigns,
            stats: {
              ...prev.data.stats,
              active: campaigns.filter((c) => c.status === "active").length,
            },
          },
        };
      }),
    [setState],
  );

  return { state, reload, replaceCampaign };
}

export interface CampaignData {
  campaign: AdCampaign;
  report: AdReport | null;
}

export type CampaignAction = "pause" | "resume" | "end";

/** One campaign, its report and the actions on it. */
export function useAdCampaign(
  id: string,
  onChange?: (campaign: AdCampaign) => void,
) {
  const fetcher = useCallback(async (): Promise<CampaignData> => {
    const campaign = await adsRepo.campaign(id);
    const report = await adsRepo.report(id).catch(() => null);
    return { campaign, report };
  }, [id]);
  const { state, setState, reload } = useAdsResource(fetcher);
  const [acting, setActing] = useState<CampaignAction | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const act = useCallback(
    async (action: CampaignAction): Promise<AdCampaign | null> => {
      setActing(action);
      setActionError(null);
      try {
        const next = await adsRepo[action](id);
        onChange?.(next);
        setState((prev) =>
          prev.status === "ready"
            ? { status: "ready", data: { ...prev.data, campaign: next } }
            : prev,
        );
        return next;
      } catch {
        setActionError(
          action === "end"
            ? "Couldn't end the campaign"
            : action === "pause"
              ? "Couldn't pause the campaign"
              : "Couldn't resume the campaign",
        );
        return null;
      } finally {
        setActing(null);
      }
    },
    [id, setState, onChange],
  );

  return { state, reload, act, acting, actionError };
}

/** The review: polls while the campaign is in review. */
export function useAdReview(id: string, pollMs = 2000) {
  const { state, reload } = useAdCampaign(id);
  const [polled, setPolled] = useState<AdCampaign | null>(null);
  const loaded = state.status === "ready" ? state.data.campaign : null;
  const campaign = polled && polled.id === id ? polled : loaded;
  const status = campaign?.status ?? null;

  useEffect(() => {
    if (status !== "in_review") return;
    const timer = setInterval(() => {
      adsRepo
        .campaign(id)
        .then(setPolled)
        .catch(() => undefined);
    }, pollMs);
    return () => clearInterval(timer);
  }, [status, id, pollMs]);

  return { state, campaign, reload };
}

export function useAdReceipts() {
  const { state, reload } = useAdsResource(loadReceipts);
  return { state, reload };
}

/** The advertiser's own looks, the pictures a campaign can promote. */
export function useAdPromotable(username: string) {
  const fetcher = useCallback(async (): Promise<Post[]> => {
    const page = await profilesRepo.posts(username);
    return page.items.slice(0, 9);
  }, [username]);
  const { state, reload } = useAdsResource(fetcher);
  return { state, reload };
}

export type AdPayState =
  | { status: "idle" }
  | { status: "paying" }
  | { status: "paid"; campaign: AdCampaign }
  | { status: "error"; code: string | null };

/** Pays a campaign: the checkout, the provider's popup, then the verify. */
export function useAdPay(id: string) {
  const [state, setState] = useState<AdPayState>({ status: "idle" });

  const pay = useCallback(async () => {
    setState({ status: "paying" });
    try {
      const res = await adsRepo.pay(id);
      if (!env.testMode && res.checkout.provider === "paystack") {
        const result = await openCheckout({
          provider: "paystack",
          reference: res.checkout.reference,
          amount_cents: res.checkout.amount_minor,
          currency: res.checkout.currency,
          email: res.checkout.email ?? "",
          public_key: res.checkout.public_key ?? "",
        });
        if (result === "cancelled") {
          setState({ status: "idle" });
          return;
        }
      }
      const campaign = await adsRepo.verifyPayment(id, res.checkout.reference);
      setState({ status: "paid", campaign });
    } catch (error) {
      setState({
        status: "error",
        code: error instanceof ApiError ? error.code : null,
      });
    }
  }, [id]);

  const reset = useCallback(() => setState({ status: "idle" }), []);
  return { state, pay, reset };
}
