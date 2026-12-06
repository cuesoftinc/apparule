// MESSAGES entities — api.md §2.8 and openapi InboxItem, Conversation,
// Message, Recipient, UnreadCounts (D70, D71, D72).
import type { AccountRef, Money } from "./reel";

export type InboxKind = "direct" | "group" | "order";

/** The order card of an order row (D71): never on a direct conversation. */
export interface OrderCard {
  request_id: string;
  order_number: string;
  thumb_url?: string;
  status: string;
  status_label?: string;
  price?: Money;
}

export interface InboxItem {
  kind: InboxKind;
  id: string;
  title: string;
  avatar_url?: string | null;
  participants?: AccountRef[];
  last_message?: {
    preview: string;
    at: string;
    sender_id?: string;
    kind?: string;
  };
  unread: number;
  muted: boolean;
  order?: OrderCard;
}

export type MemberRole = "owner" | "member";
export type MemberState = "active" | "requested" | "left" | "removed";

export interface ConversationMember {
  account: AccountRef;
  role: MemberRole;
  state: MemberState;
}

export interface Conversation {
  id: string;
  kind: "direct" | "group";
  title?: string | null;
  members: ConversationMember[];
  muted_until?: string | null;
  /** Present when the caller is the recipient of a request. */
  request?: {
    from: AccountRef;
    state: "pending" | "accepted" | "declined";
  };
  /** The composer is replaced by "You're no longer in this group". */
  locked: boolean;
  /** The caller started this chat and the other side has not accepted yet. */
  request_sent?: boolean;
  created_at?: string;
  /** Account ids typing now; the web stand-in for the realtime typing frame. */
  typing?: string[];
}

export type MessageKind =
  | "text"
  | "image"
  | "shared_post"
  | "shared_reel"
  | "shared_story"
  | "story_reply"
  | "system";

export interface SharedRef {
  type: "post" | "reel" | "story";
  id: string;
  /** false for an expired story: "Story no longer available". */
  available?: boolean;
  /** The story picture a reply shows (the web reads it off the story). */
  thumb_url?: string;
}

export interface ChatMessage {
  id: string;
  conversation_id: string;
  sender?: AccountRef;
  kind: MessageKind;
  body?: string | null;
  image_url?: string;
  shared_ref?: SharedRef;
  reaction?: string;
  reply_to_id?: string | null;
  created_at: string;
  /** A tombstone: body and image erased. */
  deleted: boolean;
}

export interface MessageCreate {
  kind: "text" | "image" | "shared_post" | "shared_reel" | "shared_story";
  body?: string;
  media_id?: string;
  shared_ref?: { type: "post" | "reel" | "story"; id: string };
  reply_to_id?: string;
}

export interface ConversationCreate {
  members: string[];
  title?: string;
  message?: MessageCreate;
}

export interface Recipient {
  account: AccountRef;
  /** Shown under the name ("Abuja"); the web mock carries it, the API does not yet. */
  city?: string;
  follows_you?: boolean;
  you_follow?: boolean;
}

export interface UnreadCounts {
  primary: number;
  requests: number;
}
