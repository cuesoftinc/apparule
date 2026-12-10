// Press and buyer accounts: outlet and store profiles with a staff check,
// event accreditation, press kits and wholesale inquiries.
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
  can_edit: boolean;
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
