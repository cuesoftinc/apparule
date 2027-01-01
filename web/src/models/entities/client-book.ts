// Tailor client book (R21): a designer's clients, their measurements and the
// consent-based shares that link a client's own Apparule account (R5).
import type { Measurement, MeasurementTemplate } from "./measurement";

export type ShareStatus = "pending" | "active" | "revoked" | "declined";

export interface ClientShare {
  id: string;
  status: ShareStatus;
  requested_by: "designer" | "client";
  username: string;
  display_name: string;
  avatar_url: string | null;
  consented_at: string | null;
  revoked_at: string | null;
}

/** The state of the consent link sent to a client with no Apparule account (flows/designer.md section 7). */
export type ClientConsentState =
  | "pending"
  | "granted"
  | "declined"
  | "withdrawn"
  | "expired"
  | "suspended"
  | "needs_agreement";

export interface ClientConsent {
  state: ClientConsentState;
  channel: "email" | "sms";
  /** The measure names the link's page listed. */
  measures: string[];
  /** The version of the text the customer saw; set once answered. */
  text_version: string | null;
  answered_by: "self" | "parent" | null;
  requested_at: string;
  expires_at: string;
  decided_at: string | null;
  withdrawn_at: string | null;
  /** The entry takes the answer given for its contact in the workspace (a deleted and re-made client). */
  inherited?: boolean;
  /** When the cooling-off after a no or a withdrawal ends; null when asking is allowed now. */
  ask_again_after?: string | null;
}

export interface Client {
  id: string;
  name: string;
  contact: string;
  notes: string;
  template: MeasurementTemplate | null;
  /** manual: the designer made the entry; shared: the client's share did. */
  origin: "manual" | "shared";
  share: ClientShare | null;
  /** The consent link sent to the client; null when none was asked. */
  consent: ClientConsent | null;
  measured_at: string | null;
  session_count: number;
  order_count: number;
  created_at: string;
  updated_at: string;
}

export interface ClientSession {
  id: string;
  /** tailor: taken or typed by the designer; shared: the client's own. */
  source: "tailor" | "shared";
  method: string;
  status: "pending_save" | "complete";
  input_height_cm: number | null;
  input_weight_kg: number | null;
  measurements: Measurement[];
  created_at: string;
}

export interface ClientOrder {
  id: string;
  order_number: string;
  caption: string;
  status: string;
  quote_cents: number | null;
  currency: string;
  created_at: string;
}

export interface ClientDetail extends Client {
  latest: Measurement[];
  sessions: ClientSession[];
  orders: ClientOrder[];
}

/** What a client sees of a share: the designer it names and its state. */
export interface MeasurementShare {
  id: string;
  status: ShareStatus;
  requested_by: "designer" | "client";
  username: string;
  display_name: string;
  avatar_url: string | null;
  consented_at: string | null;
  revoked_at: string | null;
  created_at: string;
}

export type ClientSort = "name" | "measured" | "orders" | "added";

export interface ClientInput {
  name: string;
  contact: string;
  notes: string;
  template: MeasurementTemplate | null;
}

/** POST /designer/clients/{id}/copy: where the client's copy went and until when its link works. */
export interface ClientCopySent {
  channel: "email" | "sms";
  /** The contact, masked. */
  sent_to: string;
  expires_at: string;
}

/** The client's page behind the link of their copy (POST /client-copy/open). */
export interface ClientCopy {
  /** open: shows the values; expired and stopped show none. */
  state: "open" | "expired" | "stopped";
  client_name: string;
  designer: { username: string; display_name: string };
  expires_at: string;
  measured_at: string | null;
  measurements: {
    name: string;
    value_cm: number;
    to_floor?: boolean;
    less_certain?: boolean;
  }[];
}

/** POST /designer/clients/{id}/consent: where the link went and until when it works. */
export type ClientConsentSent = ClientCopySent;

export type ConsentAgeBand = "18_plus" | "13_17" | "under_13";

/** The shop customer's page behind the consent link (POST /client-consent/open and /decision). */
export interface ClientConsentLink {
  /** open: can be answered; granted can be withdrawn; the others are final. */
  state: "open" | "granted" | "declined" | "withdrawn" | "expired" | "replaced";
  client_name: string;
  designer: { username: string; display_name: string };
  measures: string[];
  purposes: ("keep" | "make" | "copy")[];
  text_version: string;
  expires_at: string;
  decided_at: string | null;
  answered_by: "self" | "parent" | null;
  /** Set on a replaced agreement the person has already withdrawn. */
  withdrawn_at?: string | null;
}
