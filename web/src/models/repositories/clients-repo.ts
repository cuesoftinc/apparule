// The designer's client book and a client's measurement shares — api.md §2
// (/designer/clients, /me/measurement-shares).
import { apiFetch, type Page } from "@/lib/api";
import type {
  Client,
  ClientCopy,
  ClientConsentLink,
  ClientConsentSent,
  ClientCopySent,
  ClientDetail,
  ConsentAgeBand,
  ClientInput,
  ClientSort,
  MeasurementShare,
} from "../entities/client-book";
import type { MeasurementSession } from "../entities/measurement";
import { afterConsent } from "./consent";

export const clientsRepo = {
  /** GET /designer/clients: the caller's book, searched and sorted. */
  list: (query: string, sort: ClientSort, cursor?: string) => {
    const params = new URLSearchParams();
    if (query.trim()) params.set("q", query.trim());
    if (sort !== "name") params.set("sort", sort);
    if (cursor) params.set("cursor", cursor);
    const qs = params.toString();
    return apiFetch<Page<Client>>(`/v1/designer/clients${qs ? `?${qs}` : ""}`);
  },

  get: (id: string) => apiFetch<ClientDetail>(`/v1/designer/clients/${id}`),

  create: (input: ClientInput) =>
    apiFetch<ClientDetail>("/v1/designer/clients", {
      method: "POST",
      json: input,
    }),

  update: (id: string, patch: Partial<ClientInput>) =>
    apiFetch<ClientDetail>(`/v1/designer/clients/${id}`, {
      method: "PATCH",
      json: patch,
    }),

  remove: (id: string) =>
    apiFetch<void>(`/v1/designer/clients/${id}`, { method: "DELETE" }),

  /** Tape values typed by hand for a client; saved at once. */
  addManualSession: (
    id: string,
    measurements: { name: string; value_cm: number; to_floor?: boolean }[],
    idempotencyKey: string,
    body: { heightCm?: number | null; weightKg?: number | null } = {},
  ) =>
    afterConsent(() =>
      apiFetch<MeasurementSession>(`/v1/designer/clients/${id}/sessions`, {
        method: "POST",
        json: {
          method: "manual",
          measurements,
          ...(body.heightCm != null ? { input_height_cm: body.heightCm } : {}),
          ...(body.weightKg != null ? { input_weight_kg: body.weightKg } : {}),
        },
        headers: { "Idempotency-Key": idempotencyKey },
      }),
    ),

  /** The designer asks an Apparule account to share its measurements. */
  requestShare: (id: string, username: string) =>
    apiFetch<ClientDetail>(`/v1/designer/clients/${id}/share`, {
      method: "POST",
      json: { username },
    }),

  stopShare: (id: string) =>
    apiFetch<ClientDetail>(`/v1/designer/clients/${id}/share`, {
      method: "DELETE",
    }),

  /** Email or text the client their copy; the designer confirms the client agreed. */
  sendCopy: (id: string) =>
    apiFetch<ClientCopySent>(`/v1/designer/clients/${id}/copy`, {
      method: "POST",
      json: { consent_confirmed: true },
    }),

  /** Stop every link already sent for the client. */
  revokeCopies: (id: string) =>
    apiFetch<void>(`/v1/designer/clients/${id}/copy`, { method: "DELETE" }),

  /** Ask the client for consent by link; the API sends the contact an email or a text. */
  askConsent: (id: string, measures: string[]) =>
    apiFetch<ClientConsentSent>(`/v1/designer/clients/${id}/consent`, {
      method: "POST",
      json: { measures },
    }),

  /** Cancel a consent link nobody answered. */
  cancelConsent: (id: string) =>
    apiFetch<void>(`/v1/designer/clients/${id}/consent`, { method: "DELETE" }),

  /** POST /client-consent/open: the customer's page; no session. The token goes in the body, never the URL. */
  consentLink: (token: string) =>
    apiFetch<ClientConsentLink>("/v1/client-consent/open", {
      method: "POST",
      json: { token },
    }),

  /** POST /client-consent/decision: agree, decline or withdraw from the same link. */
  decideConsent: (
    token: string,
    input:
      | {
          decision: "agree" | "decline";
          text_version: string;
          age_band: ConsentAgeBand;
          answered_by: "self" | "parent";
        }
      | { decision: "withdraw" },
  ) =>
    apiFetch<ClientConsentLink>("/v1/client-consent/decision", {
      method: "POST",
      json: { token, ...input },
    }),

  /** POST /client-copy/open: the client's page; no session. The token goes in the body, never the URL. */
  copyLink: (token: string) =>
    apiFetch<ClientCopy>("/v1/client-copy/open", {
      method: "POST",
      json: { token },
    }),

  /** POST /client-copy/opt-out: no more copies from any designer to this contact. */
  stopCopies: (token: string) =>
    apiFetch<ClientCopy>("/v1/client-copy/opt-out", {
      method: "POST",
      json: { token },
    }),

  /** GET /me/measurement-shares: the client's side. */
  myShares: () => apiFetch<Page<MeasurementShare>>("/v1/me/measurement-shares"),

  shareWith: (designer: string) =>
    apiFetch<MeasurementShare>("/v1/me/measurement-shares", {
      method: "POST",
      json: { designer },
    }),

  acceptShare: (id: string) =>
    apiFetch<MeasurementShare>(`/v1/me/measurement-shares/${id}/accept`, {
      method: "POST",
    }),

  revokeShare: (id: string) =>
    apiFetch<void>(`/v1/me/measurement-shares/${id}`, { method: "DELETE" }),
};
