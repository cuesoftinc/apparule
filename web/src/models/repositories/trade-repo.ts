// Press and buyer accounts, accreditation, press kits and wholesale
// (contract: press and buyer accounts).
import { apiFetch, apiFetchBlob, type Page } from "@/lib/api";
import { accountRepo } from "./account-repo";
import { postsRepo } from "./posts-repo";
import type {
  Accreditation,
  BuyerProfile,
  BuyerWrite,
  Inquiry,
  KitDownloads,
  KitFile,
  KitFileKind,
  OrderAcceptInput,
  OrderLineInput,
  PressKit,
  PressKitWrite,
  PressAccess,
  PressProfile,
  PressPublicProfile,
  PressReplay,
  PressWrite,
  SampleRequest,
  VerificationDecision,
  VerificationKind,
  VerificationQueueItem,
  VerificationQueueState,
  WholesaleCollection,
  WholesaleLook,
  WholesaleOrder,
  WholesaleQuote,
  WholesaleTerms,
} from "../entities/trade";

const user = (username: string) => encodeURIComponent(username);

export const pressRepo = {
  /** GET /live/{id}/press-access: press role holders only; 404 when the stream is not ticketed. */
  liveAccess: (liveId: string) =>
    apiFetch<PressAccess>(`/v1/live/${user(liveId)}/press-access`),
  /** GET /press/{username}: an outlet's public page; 404 when it is not a press account. */
  publicProfile: (username: string) =>
    apiFetch<PressPublicProfile>(`/v1/press/${user(username)}`),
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
  replays: (cursor?: string) =>
    apiFetch<Page<PressReplay>>(
      `/v1/press/replays${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),
  addKitImage: (
    kitId: string,
    mediaId: string,
    caption: string,
    kind: KitFileKind = "photo",
  ) =>
    apiFetch<PressKit["images"][number]>(`/v1/press-kits/${kitId}/images`, {
      method: "POST",
      json: { media_id: mediaId, caption, kind },
    }),
  /** GET /press-kits/{id}/downloads: verified press, the owner or staff. */
  kitDownloads: (kitId: string) =>
    apiFetch<KitDownloads>(`/v1/press-kits/${kitId}/downloads`),
  /** GET /press-kits/{id}/downloads/{file_id}: one file with a fresh address. */
  kitFile: (kitId: string, fileId: string) =>
    apiFetch<KitFile & { expires_at: string }>(
      `/v1/press-kits/${kitId}/downloads/${user(fileId)}`,
    ),
  removeKitImage: (kitId: string, imageId: string) =>
    apiFetch<void>(`/v1/press-kits/${kitId}/images/${imageId}`, {
      method: "DELETE",
    }),
  /** A kit picture goes up as an `event_cover` upload. */
  uploadPicture: (image: File, onSafetyCheckStarting?: () => void) =>
    postsRepo.uploadMedia(image, {
      kind: "event_cover",
      onSafetyCheckStarting,
    }),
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

const listQuery = (as?: string, state?: string, cursor?: string) => {
  const query = new URLSearchParams();
  if (as) query.set("as", as);
  if (state) query.set("state", state);
  if (cursor) query.set("cursor", cursor);
  const tail = query.toString();
  return tail ? `?${tail}` : "";
};

export const wholesaleRepo = {
  /** POST /designers/{username}/wholesale-orders: a verified buyer's order; prices are the designer's. */
  placeOrder: (
    username: string,
    body: { inquiry_id?: string; note: string; lines: OrderLineInput[] },
  ) =>
    apiFetch<WholesaleOrder>(
      `/v1/designers/${user(username)}/wholesale-orders`,
      {
        method: "POST",
        json: body,
      },
    ),
  /** GET /me/wholesale-orders: both sides unless `as` names one. */
  orders: (as?: "buyer" | "designer", state?: string, cursor?: string) =>
    apiFetch<Page<WholesaleOrder>>(
      `/v1/me/wholesale-orders${listQuery(as, state, cursor)}`,
    ),
  order: (id: string) => apiFetch<WholesaleOrder>(`/v1/wholesale-orders/${id}`),
  acceptOrder: (id: string, body: OrderAcceptInput) =>
    apiFetch<WholesaleOrder>(`/v1/wholesale-orders/${id}/accept`, {
      method: "POST",
      json: body,
    }),
  declineOrder: (id: string, note: string) =>
    apiFetch<WholesaleOrder>(`/v1/wholesale-orders/${id}/decline`, {
      method: "POST",
      json: { note },
    }),
  cancelOrder: (id: string) =>
    apiFetch<WholesaleOrder>(`/v1/wholesale-orders/${id}/cancel`, {
      method: "POST",
    }),
  fulfillOrder: (id: string) =>
    apiFetch<WholesaleOrder>(`/v1/wholesale-orders/${id}/fulfill`, {
      method: "POST",
    }),
  /** POST /designers/{username}/sample-requests: one look in one size. */
  requestSample: (
    username: string,
    body: { post_id: string; size_label: string; note: string },
  ) =>
    apiFetch<SampleRequest>(`/v1/designers/${user(username)}/sample-requests`, {
      method: "POST",
      json: body,
    }),
  samples: (as?: "buyer" | "designer", state?: string, cursor?: string) =>
    apiFetch<Page<SampleRequest>>(
      `/v1/me/sample-requests${listQuery(as, state, cursor)}`,
    ),
  /** approve, decline (note required) or ship (the shipping note or tracking). */
  decideSample: (
    id: string,
    action: "approve" | "decline" | "ship",
    note: string,
  ) =>
    apiFetch<SampleRequest>(`/v1/sample-requests/${id}/${action}`, {
      method: "POST",
      json: { note },
    }),
  /** GET /designers/{username}/wholesale/line-sheet.csv: the file, read with the sign-in. */
  lineSheet: (username: string) =>
    apiFetchBlob(`/v1/designers/${user(username)}/wholesale/line-sheet.csv`),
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
  inquiries: (cursor?: string) =>
    apiFetch<Page<Inquiry>>(
      `/v1/me/wholesale-inquiries${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),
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

export const verificationsRepo = {
  /** GET /staff/verifications: press or buyer requests in one state (staff only). */
  list: (
    kind: VerificationKind,
    state: VerificationQueueState,
    cursor?: string,
  ) => {
    const query = new URLSearchParams({ kind, state });
    if (cursor) query.set("cursor", cursor);
    return apiFetch<Page<VerificationQueueItem>>(
      `/v1/staff/verifications?${query.toString()}`,
    );
  },
  /** POST /staff/verifications/{kind}/{username}: approve, or reject with a note. */
  decide: (
    kind: VerificationKind,
    username: string,
    decision: VerificationDecision,
    note: string,
  ) =>
    apiFetch<VerificationQueueItem>(
      `/v1/staff/verifications/${kind}/${user(username)}`,
      { method: "POST", json: { decision, note } },
    ),
};
