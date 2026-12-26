// Event tickets and designer invites — the organiser contract (R23).
import { apiFetch, type Page } from "@/lib/api";
import type {
  EventInvite,
  EventSales,
  MyEventInvite,
  MyTicket,
  TicketCheckout,
  TicketOrder,
  TicketTier,
  TicketTierWrite,
  IssuedTicket,
} from "../entities/ticketing";

let keyCounter = 0;
const idempotencyKey = (kind: string) =>
  `${kind}-${Date.now().toString(36)}-${(keyCounter += 1).toString(36)}`;

export const ticketsRepo = {
  /** GET /events/{id}/ticket-tiers */
  tiers: (eventId: string) =>
    apiFetch<{ items: TicketTier[] }>(`/v1/events/${eventId}/ticket-tiers`),

  /** POST /events/{id}/ticket-tiers: the host adds a tier. */
  addTier: (eventId: string, body: TicketTierWrite) =>
    apiFetch<TicketTier>(`/v1/events/${eventId}/ticket-tiers`, {
      method: "POST",
      json: body,
    }),

  /** PATCH /ticket-tiers/{tid} */
  updateTier: (tierId: string, body: Partial<TicketTierWrite>) =>
    apiFetch<TicketTier>(`/v1/ticket-tiers/${tierId}`, {
      method: "PATCH",
      json: body,
    }),

  /** DELETE /ticket-tiers/{tid}: refused once a ticket sold. */
  removeTier: (tierId: string) =>
    apiFetch<void>(`/v1/ticket-tiers/${tierId}`, { method: "DELETE" }),

  /** GET /events/{id}/sales: the host's sales summary. */
  sales: (eventId: string) =>
    apiFetch<EventSales>(`/v1/events/${eventId}/sales`),

  /** POST /events/{id}/tickets/checkout: a free tier confirms at once. */
  checkout: (eventId: string, tierId: string, quantity: number) =>
    apiFetch<TicketCheckout>(`/v1/events/${eventId}/tickets/checkout`, {
      method: "POST",
      json: { tier_id: tierId, quantity },
      headers: { "Idempotency-Key": idempotencyKey("ticket") },
    }),

  /** POST /ticket-orders/{id}/verify-payment: the buyer's read of the outcome. */
  verifyPayment: (orderId: string, reference?: string) =>
    apiFetch<{ order: TicketOrder; tickets: IssuedTicket[] }>(
      `/v1/ticket-orders/${orderId}/verify-payment`,
      { method: "POST", json: reference ? { reference } : {} },
    ),

  /** GET /me/tickets */
  mine: (cursor?: string) =>
    apiFetch<Page<MyTicket>>(
      `/v1/me/tickets${cursor ? `?cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),
};

export const invitesRepo = {
  /** POST /events/{id}/invites: the host invites a designer by username. */
  invite: (eventId: string, username: string, message?: string) =>
    apiFetch<EventInvite>(`/v1/events/${eventId}/invites`, {
      method: "POST",
      json: { username, ...(message ? { message } : {}) },
      headers: { "Idempotency-Key": idempotencyKey("invite") },
    }),

  /** GET /events/{id}/invites: the host's list. */
  forEvent: (eventId: string) =>
    apiFetch<Page<EventInvite>>(`/v1/events/${eventId}/invites`),

  /** DELETE /event-invites/{id}: the host withdraws a pending invite. */
  withdraw: (inviteId: string) =>
    apiFetch<void>(`/v1/event-invites/${inviteId}`, { method: "DELETE" }),

  /** GET /me/event-invites?state= */
  mine: (state?: "pending") =>
    apiFetch<Page<MyEventInvite>>(
      `/v1/me/event-invites${state ? `?state=${state}` : ""}`,
    ),

  /** POST /event-invites/{id}/accept: the API answers with the invite as the host reads it. */
  accept: (inviteId: string) =>
    apiFetch<EventInvite>(`/v1/event-invites/${inviteId}/accept`, {
      method: "POST",
    }),

  /** POST /event-invites/{id}/decline: the API answers with the invite as the host reads it. */
  decline: (inviteId: string) =>
    apiFetch<EventInvite>(`/v1/event-invites/${inviteId}/decline`, {
      method: "POST",
    }),
};
