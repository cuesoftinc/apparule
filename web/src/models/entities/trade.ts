// Press and buyer accounts: outlet and store profiles with a staff check,
// event accreditation, press kits and wholesale inquiries.
import type { AccountRef } from "./reel";

export type VerificationStatus =
  "unverified" | "pending" | "verified" | "rejected";

export interface Verification {
  status: VerificationStatus;
  badge: boolean;
  evidence_url?: string;
  evidence_note?: string;
  decision_note?: string;
  requested_at: string | null;
  decided_at: string | null;
}

export interface PressProfile {
  outlet: string;
  outlet_url: string;
  job_title: string;
  country: string;
  bio: string;
  verification: Verification;
}

export type PressWrite = Omit<PressProfile, "verification">;

export type AccreditationState =
  "requested" | "approved" | "declined" | "withdrawn";

export interface Accreditation {
  id: string;
  event_id: string;
  state: AccreditationState;
  note: string;
  decision_note: string;
  pass_code: string | null;
  created_at: string;
  decided_at: string | null;
  press?: PressProfile & { person: { username: string; display_name: string } };
  event?: { id: string; title: string; starts_at: string; ends_at: string };
}

export interface PressKit {
  id?: string;
  published: boolean;
  bio: string;
  contact: { name: string; email: string; phone: string } | null;
  contact_held: boolean;
  images: { id: string; caption: string; url: string | null }[];
  /** Lookbook pages, same shape as the images; absent on an older server. */
  lookbook?: { id: string; caption: string; url: string | null }[];
  /** True for the viewer who may download: verified press, the owner, staff. */
  downloadable?: boolean;
  can_edit: boolean;
}

export type KitFileKind = "photo" | "lookbook";

export interface KitFile {
  id: string;
  kind: KitFileKind;
  caption: string;
  filename: string;
  /** A signed original-resolution address, valid for 15 minutes. */
  url: string;
}

/** GET /press-kits/{id}/downloads. */
export interface KitDownloads {
  kit_id: string;
  bio: string;
  expires_at: string;
  files: KitFile[];
}

export interface PressKitWrite {
  bio: string;
  contact_name: string;
  contact_email: string;
  contact_phone: string;
  published: boolean;
}

export type StoreType = "retail_buyer" | "boutique";

export interface BuyerProfile {
  store_name: string;
  store_type: StoreType;
  city: string;
  country: string;
  website: string;
  about: string;
  verification: Verification;
}

export type BuyerWrite = Omit<BuyerProfile, "verification">;

export interface WholesaleTerms {
  enabled: boolean;
  min_order_units: number;
  min_order_minor: number | null;
  currency: string | null;
  lead_time_days: number;
  terms: string;
}

export interface WholesaleLook {
  post_id: string;
  caption: string;
  image_url: string | null;
  price_minor: number | null;
  currency: string;
  min_units: number;
  visible: boolean;
}

export interface WholesaleCollection {
  designer: { username: string; display_name: string };
  terms: WholesaleTerms;
  looks: WholesaleLook[];
  prices_locked: boolean;
}

export interface WholesaleQuote {
  min_units: number;
  unit_price_minor: number;
  currency: string;
  lead_time_days: number;
}

export interface InquiryMessage {
  id: string;
  sender_id: string;
  body: string;
  quote: WholesaleQuote | null;
  created_at: string;
}

export interface Inquiry {
  id: string;
  subject: string;
  state: "open" | "closed";
  as: "buyer" | "designer";
  buyer: { id: string; username: string; display_name: string };
  buyer_status: VerificationStatus;
  store_name: string;
  designer: { id: string; username: string; display_name: string };
  created_at: string;
  last_message_at: string;
  last_message: string;
  messages?: InquiryMessage[];
}

export interface PressReplay {
  id: string;
  caption: string;
  designer: { username: string; display_name: string };
  duration_ms: number;
  playback: { state: string; manifest_url?: string; poster_url?: string };
}

export type VerificationKind = "press" | "buyer";

/** What the staff queue filters by (GET /staff/verifications?state=). */
export type VerificationQueueState =
  "pending" | "verified" | "rejected" | "unverified";

/** The applicant's own details as staff read them: outlet or company. */
export interface VerificationDetail {
  url: string;
  role: string;
  city: string;
  country: string;
  about: string;
}

export interface VerificationQueueItem {
  kind: VerificationKind;
  person: AccountRef;
  /** The outlet (press) or the store (buyer). */
  name: string;
  detail: VerificationDetail;
  verification: Verification;
}

export type VerificationDecision = "approve" | "reject";

/** GET /press/{username}: an outlet's public page. Evidence fields are blank for others. */
export interface PressPublicProfile {
  person: AccountRef;
  outlet: string;
  outlet_url: string;
  job_title: string;
  country: string;
  bio: string;
  verification: Verification;
}

export type PressAccessState =
  "none" | "requested" | "approved" | "declined" | "withdrawn";

/** GET /live/{id}/press-access: where a press account stands for a ticketed stream. */
export interface PressAccess {
  event_id: string;
  verified: boolean;
  state: PressAccessState;
  can_request: boolean;
  accreditation_id: string | null;
  pass_code: string | null;
  /** The host's note on a decline. */
  decision_note?: string;
}

export type OrderState =
  "requested" | "accepted" | "declined" | "cancelled" | "fulfilled";

export interface OrderLine {
  id: string;
  post_id: string;
  caption: string;
  image_url: string | null;
  size_label: string;
  quantity: number;
  unit_price_minor: number;
  accepted_unit_price_minor: number | null;
}

/** A wholesale order; the totals count the accepted unit price once there is one. */
export interface WholesaleOrder {
  id: string;
  state: OrderState;
  as: "buyer" | "designer";
  buyer: AccountRef;
  store_name: string;
  designer: AccountRef;
  inquiry_id: string | null;
  currency: string;
  note: string;
  decision_note: string;
  lead_time_days: number | null;
  total_units: number;
  total_minor: number;
  lines: OrderLine[];
  created_at: string;
  decided_at: string | null;
  fulfilled_at: string | null;
  cancelled_at: string | null;
}

/** What a buyer sends for one line; the price is the designer's, never the client's. */
export interface OrderLineInput {
  post_id: string;
  size_label: string;
  quantity: number;
}

export interface OrderAcceptInput {
  note: string;
  lead_time_days?: number;
  lines?: { line_id: string; unit_price_minor: number }[];
}

export type SampleState = "requested" | "approved" | "shipped" | "declined";

export interface SampleRequest {
  id: string;
  state: SampleState;
  as: "buyer" | "designer";
  buyer: AccountRef;
  store_name: string;
  designer: AccountRef;
  post_id: string;
  caption: string;
  image_url: string | null;
  size_label: string;
  note: string;
  /** The decline reason, or the shipping note. */
  decision_note: string;
  created_at: string;
  decided_at: string | null;
  shipped_at: string | null;
}
