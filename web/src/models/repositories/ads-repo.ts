// Ads repository — api.md §2.10: rate card, estimate, campaigns and their
// life (submit, pay, pause, resume, end, cancel), reports and receipts.
import { apiFetch, type Page } from "@/lib/api";
import type {
  AdCampaign,
  AdCampaignInput,
  AdCampaignPatch,
  AdCheckout,
  AdEstimate,
  AdEstimateRequest,
  AdRateCard,
  AdReceipt,
  AdReport,
  AdStatus,
} from "../entities/ads";

let keyCounter = 0;
const idempotencyKey = () =>
  `ads-${Date.now().toString(36)}-${(keyCounter += 1).toString(36)}`;

export const adsRepo = {
  /**
   * GET /ads/rate-card. With no currency the card is in the account's own
   * currency, else that of `region` (the viewer's own); none is assumed.
   */
  rateCard: (currency?: string, region?: string | null) => {
    const query = new URLSearchParams();
    if (currency) query.set("currency", currency);
    else if (region) query.set("region", region);
    const text = query.toString();
    return apiFetch<AdRateCard>(`/v1/ads/rate-card${text ? `?${text}` : ""}`);
  },

  /** POST /ads/estimate */
  estimate: (body: AdEstimateRequest) =>
    apiFetch<AdEstimate>("/v1/ads/estimate", { method: "POST", json: body }),

  /** GET /ads/campaigns?status&cursor */
  campaigns: (status?: AdStatus, cursor?: string | null) => {
    const query = new URLSearchParams();
    if (status) query.set("status", status);
    if (cursor) query.set("cursor", cursor);
    const text = query.toString();
    return apiFetch<Page<AdCampaign>>(
      `/v1/ads/campaigns${text ? `?${text}` : ""}`,
    );
  },

  /** GET /ads/campaigns/{id} */
  campaign: (id: string) => apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}`),

  /** POST /ads/campaigns: a draft. */
  create: (body: AdCampaignInput) =>
    apiFetch<AdCampaign>("/v1/ads/campaigns", {
      method: "POST",
      json: body,
      headers: { "Idempotency-Key": idempotencyKey() },
    }),

  /** PATCH /ads/campaigns/{id} */
  update: (id: string, body: AdCampaignPatch) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}`, {
      method: "PATCH",
      json: body,
    }),

  /** DELETE /ads/campaigns/{id}: a draft only. */
  remove: (id: string) =>
    apiFetch<void>(`/v1/ads/campaigns/${id}`, { method: "DELETE" }),

  /** POST /ads/campaigns/{id}/submit: draft to in_review. */
  submit: (id: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/submit`, { method: "POST" }),

  /** POST /ads/campaigns/{id}/pay: after approved only. */
  pay: (id: string) =>
    apiFetch<AdCheckout>(`/v1/ads/campaigns/${id}/pay`, {
      method: "POST",
      headers: { "Idempotency-Key": idempotencyKey() },
    }),

  /** POST /ads/campaigns/{id}/verify-payment */
  verifyPayment: (id: string, reference: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/verify-payment`, {
      method: "POST",
      json: { reference },
    }),

  pause: (id: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/pause`, { method: "POST" }),
  resume: (id: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/resume`, { method: "POST" }),
  end: (id: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/end`, { method: "POST" }),
  cancel: (id: string) =>
    apiFetch<AdCampaign>(`/v1/ads/campaigns/${id}/cancel`, { method: "POST" }),

  /** GET /ads/campaigns/{id}/report?breakdown=day */
  report: (id: string) =>
    apiFetch<AdReport>(`/v1/ads/campaigns/${id}/report?breakdown=day`),

  /** GET /ads/receipts */
  receipts: (cursor?: string | null) =>
    apiFetch<Page<AdReceipt>>(
      `/v1/ads/receipts${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /** GET /ads/serves/{id}/why: the plain reasons this ad was picked. */
  why: (serveId: string) =>
    apiFetch<{ reasons: string[] }>(
      `/v1/ads/serves/${encodeURIComponent(serveId)}/why`,
    ),

  /** POST /ads/serves/{id}/hide: the viewer never sees this ad again. */
  hide: (serveId: string) =>
    apiFetch<void>(`/v1/ads/serves/${encodeURIComponent(serveId)}/hide`, {
      method: "POST",
      json: {},
    }),

  /** POST /ads/events: one impression or click for a serve. */
  event: (serveId: string, click: boolean) =>
    apiFetch<void>("/v1/ads/events", {
      method: "POST",
      json: {
        events: [
          {
            serve_id: serveId,
            kind: click ? "click" : "impression",
            at: new Date().toISOString(),
          },
        ],
      },
    }),
};
