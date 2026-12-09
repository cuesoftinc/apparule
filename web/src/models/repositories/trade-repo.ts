// Press and buyer accounts, accreditation, press kits and wholesale
// (contract: press and buyer accounts).
import { apiFetch, type Page } from "@/lib/api";
import { accountRepo } from "./account-repo";
import { postsRepo } from "./posts-repo";
import type {
  Accreditation,
  BuyerProfile,
  BuyerWrite,
  Inquiry,
  PressKit,
  PressKitWrite,
  PressProfile,
  PressReplay,
  PressWrite,
  WholesaleCollection,
  WholesaleLook,
  WholesaleQuote,
  WholesaleTerms,
} from "../entities/trade";

const user = (username: string) => encodeURIComponent(username);

export const pressRepo = {
  /** GET /me/press-profile; 403 press_required when the role is off. */
  mine: () => apiFetch<PressProfile>("/v1/me/press-profile"),
  /** PUT /me/press-profile: turns the role on. */
  save: (body: PressWrite) =>
    apiFetch<PressProfile>("/v1/me/press-profile", {
      method: "PUT",
      json: body,
    }),
  leave: () => apiFetch<void>("/v1/me/press-profile", { method: "DELETE" }),
  requestVerification: (body: { evidence_url: string; note: string }) =>
    apiFetch<PressProfile>("/v1/me/press-profile/verification", {
      method: "POST",
      json: body,
    }),
  accreditations: () => apiFetch<Page<Accreditation>>("/v1/me/accreditations"),
  requestAccreditation: (eventId: string, note: string) =>
    apiFetch<Accreditation>(`/v1/events/${eventId}/accreditations`, {
      method: "POST",
      json: { note },
    }),
  eventAccreditations: (eventId: string) =>
    apiFetch<Page<Accreditation>>(`/v1/events/${eventId}/accreditations`),
  decide: (id: string, approve: boolean) =>
    apiFetch<Accreditation>(
      `/v1/accreditations/${id}/${approve ? "approve" : "decline"}`,
      { method: "POST" },
    ),
  designerKit: (username: string) =>
    apiFetch<PressKit>(`/v1/designers/${user(username)}/press-kit`),
  myKit: async () => pressRepo.designerKit((await accountRepo.me()).username),
  eventKit: (eventId: string) =>
    apiFetch<PressKit>(`/v1/events/${user(eventId)}/press-kit`),
  saveEventKit: (eventId: string, body: PressKitWrite) =>
    apiFetch<PressKit>(`/v1/events/${user(eventId)}/press-kit`, {
      method: "PUT",
      json: body,
    }),
  saveKit: (body: PressKitWrite) =>
    apiFetch<PressKit>("/v1/me/press-kit", { method: "PUT", json: body }),
  replays: () => apiFetch<Page<PressReplay>>("/v1/press/replays"),
  addKitImage: (kitId: string, mediaId: string, caption: string) =>
    apiFetch<PressKit["images"][number]>(`/v1/press-kits/${kitId}/images`, {
      method: "POST",
      json: { media_id: mediaId, caption },
    }),
  removeKitImage: (kitId: string, imageId: string) =>
    apiFetch<void>(`/v1/press-kits/${kitId}/images/${imageId}`, {
      method: "DELETE",
    }),
  /** A kit picture goes up as an `event_cover` upload. */
  uploadPicture: (image: File) =>
    postsRepo.uploadMedia(image, { kind: "event_cover" }),
};

export const buyerRepo = {
  mine: () => apiFetch<BuyerProfile>("/v1/me/buyer-profile"),
  save: (body: BuyerWrite) =>
    apiFetch<BuyerProfile>("/v1/me/buyer-profile", {
      method: "PUT",
      json: body,
    }),
  leave: () => apiFetch<void>("/v1/me/buyer-profile", { method: "DELETE" }),
  requestVerification: (body: { evidence_url: string; note: string }) =>
    apiFetch<BuyerProfile>("/v1/me/buyer-profile/verification", {
      method: "POST",
      json: body,
    }),
};

export const wholesaleRepo = {
  mine: () =>
    apiFetch<{ terms: WholesaleTerms; looks?: WholesaleLook[] }>(
      "/v1/me/wholesale",
    ),
  /** PUT /me/wholesale/looks/{post_id}: price one look for buyers. */
  saveLook: (
    postId: string,
    body: { price_minor: number; currency: string; min_units: number },
  ) =>
    apiFetch<unknown>(`/v1/me/wholesale/looks/${user(postId)}`, {
      method: "PUT",
      json: { ...body, visible: true },
    }),
  /** DELETE /me/wholesale/looks/{post_id}: takes the look out of the collection. */
  removeLook: (postId: string) =>
    apiFetch<void>(`/v1/me/wholesale/looks/${user(postId)}`, {
      method: "DELETE",
    }),
  save: (body: WholesaleTerms) =>
    apiFetch<WholesaleTerms>("/v1/me/wholesale", { method: "PUT", json: body }),
  collection: (username: string) =>
    apiFetch<WholesaleCollection>(`/v1/designers/${user(username)}/wholesale`),
  start: (username: string, body: { subject: string; message: string }) =>
    apiFetch<Inquiry>(`/v1/designers/${user(username)}/wholesale-inquiries`, {
      method: "POST",
      json: body,
    }),
  inquiries: () => apiFetch<Page<Inquiry>>("/v1/me/wholesale-inquiries"),
  inquiry: (id: string) => apiFetch<Inquiry>(`/v1/wholesale-inquiries/${id}`),
  reply: (id: string, body: string, quote?: WholesaleQuote) =>
    apiFetch<unknown>(`/v1/wholesale-inquiries/${id}/messages`, {
      method: "POST",
      json: { body, quote: quote ?? null },
    }),
  close: (id: string) =>
    apiFetch<Inquiry>(`/v1/wholesale-inquiries/${id}/close`, {
      method: "POST",
    }),
};
