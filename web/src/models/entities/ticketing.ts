// Event tickets and designer invites (R23): the API contract's tier, order,
// ticket and invite shapes. Money is minor units plus an ISO currency.
import type { AccountRef } from "./reel";

export interface TicketTier {
  id: string;
  event_id: string;
  name: string;
  price_minor: number;
  currency: string;
  quantity: number;
  sold: number;
  remaining: number;
}

export interface TicketTierWrite {
  name: string;
  price_minor: number;
  currency: string;
  quantity: number;
}

export type TicketOrderStatus = "pending" | "paid" | "failed" | "refunded";

export interface TicketOrder {
  id: string;
  status: TicketOrderStatus;
  quantity: number;
  amount_minor: number;
  currency: string;
  reference: string;
  tier: TicketTier;
}

export interface TicketCheckout {
  order: TicketOrder;
  checkout: { provider: string; url: string | null };
}

export interface IssuedTicket {
  id: string;
  code: string;
}

export interface TicketEventSummary {
  id: string;
  title: string;
  starts_at: string;
  ends_at: string;
  timezone: string;
  cover_url: string | null;
  venue?: { name: string; city: string; country: string };
  online: boolean;
  host?: AccountRef;
}

export interface MyTicket {
  ticket: IssuedTicket;
  order: TicketOrder;
  event: TicketEventSummary;
}

export interface EventSales {
  sold: number;
  gross_minor: number;
  currency: string;
  /** One row per tier: the tier as GET /events/{id}/ticket-tiers reads it, and its paid sales. */
  by_tier: {
    tier: TicketTier;
    sold: number;
    gross_minor: number;
  }[];
}

export type InviteState = "pending" | "accepted" | "declined" | "withdrawn";

/** What the invited designer sees: a withdrawn invite is gone from their list. */
export type MyInviteState = "pending" | "accepted" | "declined";

/** One invite as the host reads it (GET /events/{id}/invites). */
export interface EventInvite {
  id: string;
  event_id: string;
  state: InviteState;
  message: string;
  invitee: AccountRef;
  created_at: string;
  responded_at: string | null;
}

/** One invite as the invited designer reads it (GET /me/event-invites). */
export interface MyEventInvite {
  id: string;
  state: MyInviteState;
  message: string;
  event: {
    id: string;
    title: string;
    starts_at: string;
    ends_at: string;
    timezone: string;
    cover_url: string | null;
    host?: AccountRef;
  };
  created_at: string;
}
