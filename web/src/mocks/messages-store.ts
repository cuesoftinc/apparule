// Mock messaging (api.md §2.8, D70 to D72): inbox, requests, conversations,
// groups, messages. State lives on MockStore (`chat`); these are pure
// functions over it, as stories.ts is. Order rows come from the store's
// orders (an order thread opens the order); everything else is seeded here.
import { publicAsset } from "@/lib/public-asset";
import type {
  AccountRef,
  ChatMessage,
  Conversation,
  ConversationCreate,
  InboxItem,
  MemberRole,
  MemberState,
  MessageCreate,
  Recipient,
  UnreadCounts,
} from "@/models";
import { formatMoney } from "@/lib/format";
import { MockApiError } from "./http";
import type { MockStore } from "./store";

const MINUTE = 60 * 1000;
const MAX_MEMBERS = 32;
const REPLY_DELAY_MS = 1600;

interface Person {
  username: string;
  display_name: string;
  city: string;
  designer: boolean;
  avatar: string;
  /** The viewer follows this person (a first message to them is not a request). */
  followed: boolean;
}

const PEOPLE: Person[] = [
  p("nnekaobi", "Nneka Obi", "Lagos", false, "outfit-w00", true),
  p("chidiokafor", "Chidi Okafor", "Enugu", false, "outfit-w13", true),
  p("kolastudio", "Kola Studio", "Lagos", true, "outfit-w18", true),
  p("tundebello", "Tunde Bello", "Abuja", false, "outfit-w15", true),
  p("emekaeze", "Emeka Eze", "Accra", false, "outfit-w16", true),
  p("femiadeyemi", "Femi Adeyemi", "London", false, "outfit-w14", true),
  p("toluadeyemi", "Tolu Adeyemi", "Lagos", false, "outfit-w01", false),
  p("adaeze", "Ada Eze", "Lagos", false, "outfit-w10", false),
];

function p(
  username: string,
  display_name: string,
  city: string,
  designer: boolean,
  avatar: string,
  followed: boolean,
): Person {
  return {
    username,
    display_name,
    city,
    designer,
    avatar: publicAsset(`/demo/${avatar}.jpg`),
    followed,
  };
}

export interface MemberRow {
  username: string;
  role: MemberRole;
  state: MemberState;
}

export interface ConvRow {
  id: string;
  kind: "direct" | "group";
  title: string | null;
  /** Every member, the viewer included (the viewer is `kiki.adeyemi`). */
  members: MemberRow[];
  /** The viewer is the recipient of a request and has not answered it. */
  incoming_request: boolean;
  /** The viewer wrote first to someone who has not accepted. */
  request_sent: boolean;
  declined: boolean;
  muted: boolean;
  unread: number;
  created_by: string;
  created_at: number;
}

export interface MsgRow {
  id: string;
  conversation_id: string;
  sender: string | null;
  kind: ChatMessage["kind"];
  body: string | null;
  image_url?: string;
  attachments?: { id: string; url: string }[];
  shared_ref?: ChatMessage["shared_ref"];
  reply_to_id?: string | null;
  created_at: number;
  /** Hidden until this instant: the scripted reply that follows a typing pulse. */
  visible_at: number;
  deleted: boolean;
  /** The viewer's reaction. */
  my_reaction?: string;
}

export interface ChatState {
  conversations: ConvRow[];
  messages: MsgRow[];
  seq: number;
  /** Conversations that show the other side typing until the viewer writes. */
  typing: Set<string>;
  reports: { subject_kind: string; subject_id: string }[];
}

const VIEWER = "kiki.adeyemi";

function person(username: string): Person | undefined {
  return PEOPLE.find((x) => x.username === username);
}

/** A chat member the messages seed knows and the main store has no account
 * for, as the block route needs them (they can be blocked from a chat). */
export function messagePerson(
  username: string,
):
  | { id: string; username: string; display_name: string; avatar_url: string }
  | undefined {
  const known = person(username);
  return known
    ? {
        id: `acc-${known.username}`,
        username: known.username,
        display_name: known.display_name,
        avatar_url: known.avatar,
      }
    : undefined;
}

function refOf(store: MockStore, username: string): AccountRef {
  const known = person(username);
  if (known) {
    return {
      id: `acc-${known.username}`,
      username: known.username,
      display_name: known.display_name,
      avatar_url: known.avatar,
      is_designer: known.designer,
      verified: store.designerByUsername(known.username)?.verified ?? false,
    };
  }
  const account = store.accounts.find((a) => a.username === username);
  if (!account) throw new MockApiError("not_found", "Account not found", 404);
  return {
    id: account.id,
    username: account.username,
    display_name: account.display_name,
    avatar_url: account.avatar_url,
    is_designer: account.designer.enabled,
    verified: store.designerByUsername(account.username)?.verified ?? false,
  };
}

/** An account id (`acc-…`) or a username → the username. */
function usernameOf(store: MockStore, idOrUsername: string): string {
  const byId = store.accounts.find((a) => a.id === idOrUsername);
  if (byId) return byId.username;
  if (idOrUsername.startsWith("acc-")) {
    const bare = idOrUsername.slice(4);
    if (person(bare)) return bare;
  }
  return idOrUsername;
}

function ago(minutes: number): number {
  return Date.now() - minutes * MINUTE;
}

function row(
  id: string,
  kind: ConvRow["kind"],
  others: [string, MemberRole?][],
  extra: Partial<ConvRow> = {},
): ConvRow {
  return {
    id,
    kind,
    title: null,
    members: [
      { username: VIEWER, role: "member", state: "active" },
      ...others.map(([username, role]) => ({
        username,
        role: role ?? ("member" as MemberRole),
        state: "active" as MemberState,
      })),
    ],
    incoming_request: false,
    request_sent: false,
    declined: false,
    muted: false,
    unread: 0,
    created_by: others[0]![0],
    created_at: ago(60 * 24 * 7),
    ...extra,
  };
}

let msgSeq = 0;
function msg(
  conversation_id: string,
  sender: string | null,
  minutesAgo: number,
  body: string | null,
  extra: Partial<MsgRow> = {},
): MsgRow {
  const at = ago(minutesAgo);
  return {
    id: `msg-${conversation_id}-${++msgSeq}`,
    conversation_id,
    sender,
    kind: "text",
    body,
    created_at: at,
    visible_at: at,
    deleted: false,
    ...extra,
  };
}

export function seedChat(): ChatState {
  msgSeq = 0;
  const conversations: ConvRow[] = [
    row("conv-nneka", "direct", [["nnekaobi"]], { unread: 1 }),
    row(
      "conv-atelier-fans",
      "group",
      [["kolastudio", "owner"], ["chidiokafor"], ["tundebello"]],
      { title: "Atelier Fans", unread: 1, created_by: "kolastudio" },
    ),
    row("conv-tunde", "direct", [["tundebello"]]),
    row(
      "conv-lfw-crew",
      "group",
      [["femiadeyemi", "owner"], ["emekaeze"], ["chidiokafor"]],
      { title: "Lagos Fashion Week Crew", created_by: "femiadeyemi" },
    ),
    row("conv-request-tolu", "direct", [["toluadeyemi"]], {
      incoming_request: true,
      unread: 1,
    }),
    row("conv-request-femi", "direct", [["femiadeyemi"]], {
      incoming_request: true,
    }),
    row("conv-sent-ada", "direct", [["adaeze"]], { request_sent: true }),
  ];
  const messages: MsgRow[] = [
    msg(
      "conv-nneka",
      "nnekaobi",
      90,
      "Can you make it in ivory, with slightly longer sleeves?",
    ),
    msg(
      "conv-nneka",
      VIEWER,
      60,
      "Yes, I can do ivory with longer sleeves. Ready in five days.",
    ),
    msg("conv-nneka", "nnekaobi", 2, "Love the colour!", {
      kind: "story_reply",
      shared_ref: {
        type: "story",
        id: "story-demo-1",
        available: true,
        thumb_url: publicAsset("/demo/outfit-w10.jpg"),
      },
    }),
    msg("conv-atelier-fans", "kolastudio", 120, "Nneka joined the group", {
      kind: "system",
      sender: null,
    }),
    msg("conv-atelier-fans", "chidiokafor", 14, "I can bring the fabric"),
    msg("conv-tunde", "tundebello", 180, "Sent a look", {
      kind: "shared_post",
      shared_ref: { type: "post", id: "post-agbada", available: true },
    }),
    msg("conv-lfw-crew", "femiadeyemi", 2880, "Doors open at 6pm"),
    msg(
      "conv-request-tolu",
      "toluadeyemi",
      180,
      "Hi, I love your Ankara suit. Is it available in my size?",
    ),
    msg("conv-request-femi", "femiadeyemi", 1440, "Do you ship to London?"),
    msg(
      "conv-sent-ada",
      VIEWER,
      45,
      "Hi Ada, yes, the Ankara suit is available in your size.",
    ),
  ];
  return {
    conversations,
    messages,
    seq: 0,
    typing: new Set(["conv-nneka"]),
    reports: [],
  };
}

// -- helpers -----------------------------------------------------------------

function conv(store: MockStore, id: string): ConvRow {
  const c = store.chat.conversations.find((x) => x.id === id);
  if (!c) throw new MockApiError("not_found", "Conversation not found", 404);
  return c;
}

function viewerMember(c: ConvRow): MemberRow | undefined {
  return c.members.find((m) => m.username === VIEWER);
}

function mine(store: MockStore, viewer: string, id: string): ConvRow {
  if (viewer !== VIEWER) {
    throw new MockApiError("not_found", "Conversation not found", 404);
  }
  const c = conv(store, id);
  if (!viewerMember(c)) {
    throw new MockApiError("not_found", "Conversation not found", 404);
  }
  return c;
}

function now(): number {
  return Date.now();
}

function visibleMessages(store: MockStore, id: string): MsgRow[] {
  const t = now();
  return store.chat.messages
    .filter((m) => m.conversation_id === id && m.visible_at <= t)
    .sort((a, b) => a.created_at - b.created_at);
}

function lastOf(store: MockStore, id: string): MsgRow | undefined {
  return visibleMessages(store, id).at(-1);
}

/** A link in text reads `[link removed]` in the Requests folder (D71). */
export function redactLinks(text: string): string {
  return text.replace(
    /(?:https?:\/\/|www\.)\S+|\b[\w.+-]+@[\w-]+\.[\w.-]+\b|\b[\w-]+\.(?:com|ng|io|co|net|org)\b\S*/gi,
    "[link removed]",
  );
}

function previewOf(store: MockStore, m: MsgRow, c: ConvRow): string {
  if (m.deleted) return "This message was deleted";
  let text: string;
  switch (m.kind) {
    case "shared_post":
    case "shared_reel": {
      let title = "a look";
      const post = store.posts.find((x) => x.id === m.shared_ref?.id);
      if (post) title = post.caption.split(/\s[—-]\s|\./)[0]!.slice(0, 28);
      text = `Sent a look · ${title}`;
      break;
    }
    case "image":
      text = "Sent a photo";
      break;
    default:
      text = m.body ?? "";
  }
  if (c.incoming_request) text = redactLinks(text);
  const sender = m.sender && m.sender !== VIEWER ? person(m.sender) : undefined;
  if (c.kind === "group" && sender && m.kind !== "system") {
    return `${sender.display_name.split(" ")[0]}: ${text}`;
  }
  return text;
}

function accountsOf(store: MockStore, c: ConvRow): AccountRef[] {
  return c.members
    .filter((m) => m.username !== VIEWER && m.state === "active")
    .map((m) => refOf(store, m.username));
}

const ORDER_LABEL: Record<string, string> = {
  requested: "Requested",
  quoted: "Quoted",
  paid: "Paid",
  in_progress: "In progress",
  shipped: "Shipped",
  delivered: "Delivered",
  refunded: "Refunded",
  declined: "Declined",
  disputed: "Disputed",
  cancelled: "Cancelled",
};

function orderRows(store: MockStore, viewer: string): InboxItem[] {
  const account = store.accounts.find((a) => a.username === viewer);
  if (!account) return [];
  const designer = store.designers.find((d) => d.username === viewer);
  return store.orders
    .filter(
      (o) =>
        o.customer.id === account.id ||
        (designer !== undefined && o.designer.id === designer.id),
    )
    .map((o) => {
      const other = o.customer.id === account.id ? o.designer : o.customer;
      const otherAccount = store.accounts.find((a) => a.id === other.id);
      const otherDesigner = store.designers.find((d) => d.id === other.id);
      const title =
        otherAccount?.display_name ??
        otherDesigner?.display_name ??
        other.username;
      const amount = o.quote_cents ?? o.budget_cents;
      const label = ORDER_LABEL[o.status] ?? o.status;
      const last = o.events.at(-1)?.created_at ?? o.created_at;
      return {
        kind: "order" as const,
        id: o.id,
        title,
        avatar_url: o.post.thumb_url,
        // service.messaging orderItem: the other side, and a system line.
        participants: [refOf(store, other.username)],
        last_message: {
          preview:
            amount === null
              ? label
              : `${label} · ${formatMoney(amount, o.currency)}`,
          at: last,
          kind: "system",
        },
        unread: 0,
        muted: false,
        order: {
          request_id: o.id,
          order_number: o.order_number,
          thumb_url: o.post.thumb_url,
          status: o.status,
          status_label: label,
          ...(amount !== null
            ? { price: { amount_minor: amount, currency: o.currency } }
            : {}),
        },
      };
    });
}

function inboxItem(store: MockStore, c: ConvRow): InboxItem | null {
  const last = lastOf(store, c.id);
  if (!last) return null;
  const others = accountsOf(store, c);
  const title =
    c.kind === "group"
      ? (c.title ?? others.map((o) => o.display_name).join(", "))
      : (others[0]?.display_name ?? "Apparule account");
  const requested = c.incoming_request;
  return {
    kind: c.kind,
    id: c.id,
    title: requested ? redactLinks(title) : title,
    avatar_url: others[0]?.avatar_url ?? null,
    participants: others.slice(0, 2),
    last_message: {
      preview: previewOf(store, last, c),
      at: new Date(last.created_at).toISOString(),
      ...(last.sender ? { sender_id: refOf(store, last.sender).id } : {}),
      kind: last.kind,
    },
    unread: c.unread,
    muted: c.muted,
  };
}

// -- inbox -------------------------------------------------------------------

export function inbox(
  store: MockStore,
  viewer: string,
  folder: "primary" | "requests",
): InboxItem[] {
  if (viewer !== VIEWER) {
    return folder === "primary" ? orderRows(store, viewer) : [];
  }
  const wantRequests = folder === "requests";
  const rows = store.chat.conversations
    .filter((c) => viewerMember(c) !== undefined && !c.declined)
    .filter((c) => c.incoming_request === wantRequests)
    // A direct chat with a blocked account disappears for the pair
    // (flows/trust-safety.md §3); a group survives.
    .filter(
      (c) =>
        c.kind !== "direct" ||
        !c.members.some(
          (m) =>
            m.username !== VIEWER && store.blockedEither(VIEWER, m.username),
        ),
    )
    .map((c) => inboxItem(store, c))
    .filter((x): x is InboxItem => x !== null);
  const all = wantRequests ? rows : [...rows, ...orderRows(store, viewer)];
  return all.sort(
    (a, b) =>
      new Date(b.last_message?.at ?? 0).getTime() -
      new Date(a.last_message?.at ?? 0).getTime(),
  );
}

export function unreadCounts(store: MockStore, viewer: string): UnreadCounts {
  const own = viewer === VIEWER ? store.chat.conversations : [];
  const count = (requests: boolean) =>
    own.filter(
      (c) => !c.declined && c.incoming_request === requests && c.unread > 0,
    ).length;
  return { primary: count(false), requests: count(true) };
}

export function recipients(
  store: MockStore,
  viewer: string,
  q: string,
): Recipient[] {
  const needle = q.trim().toLowerCase();
  return PEOPLE.filter((x) => x.username !== viewer)
    .filter((x) =>
      needle
        ? x.display_name.toLowerCase().includes(needle) ||
          x.username.includes(needle)
        : x.followed,
    )
    .map((x) => ({
      account: refOf(store, x.username),
      city: x.city,
      you_follow: x.followed,
      follows_you: x.followed,
    }));
}

// -- conversations -----------------------------------------------------------

export function conversationView(
  store: MockStore,
  id: string,
  viewer: string,
): Conversation {
  const c = mine(store, viewer, id);
  const me = viewerMember(c)!;
  const gone = me.state === "left" || me.state === "removed";
  const requestFrom = c.members.find((m) => m.username !== VIEWER);
  const typing =
    store.chat.typing.has(c.id) ||
    store.chat.messages.some(
      (m) => m.conversation_id === c.id && m.visible_at > now(),
    );
  const other = accountsOf(store, c)[0];
  return {
    id: c.id,
    kind: c.kind,
    title: c.kind === "group" ? c.title : (other?.display_name ?? null),
    members: c.members.map((m) => ({
      account: refOf(store, m.username),
      role: m.role,
      state: m.state,
    })),
    muted_until: c.muted
      ? new Date(now() + 365 * 24 * 60 * MINUTE).toISOString()
      : null,
    ...(c.incoming_request && requestFrom
      ? {
          request: {
            from: {
              ...refOf(store, requestFrom.username),
              display_name: redactLinks(
                refOf(store, requestFrom.username).display_name,
              ),
            },
            state: "pending" as const,
          },
        }
      : {}),
    locked: gone,
    request_sent: c.request_sent,
    created_at: new Date(c.created_at).toISOString(),
    ...(typing && !gone && other ? { typing: [other.id] } : {}),
  };
}

export function createConversation(
  store: MockStore,
  viewer: string,
  input: ConversationCreate,
): { conversation: Conversation; created: boolean } {
  if (input.members.length === 0) {
    throw new MockApiError("validation_failed", "Pick someone to message", 422);
  }
  const usernames = input.members.map((m) => usernameOf(store, m));
  if (usernames.length + 1 > MAX_MEMBERS) {
    throw new MockApiError(
      "conversation_full",
      "A group holds up to 32 people",
      409,
    );
  }
  for (const u of usernames) {
    if (!person(u) && !store.accounts.some((a) => a.username === u)) {
      throw new MockApiError(
        "messaging_unavailable",
        "You can't message this account",
        409,
      );
    }
  }
  if (usernames.length === 1) {
    const other = usernames[0]!;
    const existing = store.chat.conversations.find(
      (c) =>
        c.kind === "direct" &&
        c.members.some((m) => m.username === other) &&
        viewerMember(c) !== undefined,
    );
    if (existing) {
      if (input.message) sendMessage(store, existing.id, viewer, input.message);
      return {
        conversation: conversationView(store, existing.id, viewer),
        created: false,
      };
    }
  }
  const id = `conv-${++store.chat.seq}-${Date.now().toString(36)}`;
  const known = usernames.every((u) => person(u)?.followed);
  const others: [string][] = usernames.map((u) => [u]);
  const created = row(id, usernames.length === 1 ? "direct" : "group", others, {
    title: usernames.length === 1 ? null : input.title?.trim() || null,
    created_by: VIEWER,
    request_sent: usernames.length === 1 && !known,
  });
  if (usernames.length > 1) {
    created.members[0]!.role = "owner";
    store.chat.messages.push(
      msg(id, null, 0, "You created the group", { kind: "system" }),
    );
  }
  store.chat.conversations.push(created);
  if (input.message) sendMessage(store, id, viewer, input.message);
  return { conversation: conversationView(store, id, viewer), created: true };
}

export function patchConversation(
  store: MockStore,
  id: string,
  viewer: string,
  patch: { title?: string; muted_until?: string | null },
): Conversation {
  const c = mine(store, viewer, id);
  if (patch.title !== undefined) {
    if (c.kind !== "group" || viewerMember(c)!.role !== "owner") {
      throw new MockApiError("forbidden", "Only the owner can rename", 403);
    }
    c.title = patch.title.trim() || c.title;
  }
  if (patch.muted_until !== undefined) c.muted = patch.muted_until !== null;
  return conversationView(store, id, viewer);
}

// -- messages ----------------------------------------------------------------

/** The quote a reply carries: the original's first words, links withheld in Requests. */
function quoteOf(
  store: MockStore,
  m: MsgRow,
  held: boolean,
): ChatMessage["reply_to"] | undefined {
  if (!m.reply_to_id || m.deleted) return undefined;
  const original = store.chat.messages.find(
    (x) => x.id === m.reply_to_id && x.conversation_id === m.conversation_id,
  );
  if (!original) return undefined;
  const sender = original.sender ? refOf(store, original.sender) : undefined;
  const text = original.body
    ? held && original.sender !== VIEWER
      ? redactLinks(original.body)
      : original.body
    : "";
  const photos = original.attachments?.length ?? (original.image_url ? 1 : 0);
  return {
    id: original.id,
    ...(sender && !original.deleted ? { sender } : {}),
    kind: original.kind,
    preview: original.deleted
      ? ""
      : text.length > 120
        ? `${text.slice(0, 120)}…`
        : text ||
          (original.kind === "image"
            ? photos > 1
              ? `${photos} photos`
              : "Photo"
            : ""),
    deleted: original.deleted,
  };
}

function messageView(store: MockStore, m: MsgRow, c: ConvRow): ChatMessage {
  const held = c.incoming_request;
  const sender = m.sender ? refOf(store, m.sender) : undefined;
  return {
    id: m.id,
    conversation_id: m.conversation_id,
    ...(sender ? { sender } : {}),
    kind: m.kind,
    body: m.deleted
      ? null
      : m.body === null
        ? null
        : held
          ? redactLinks(m.body)
          : m.body,
    ...(m.image_url && !held && !m.deleted ? { image_url: m.image_url } : {}),
    ...(m.attachments && m.attachments.length > 0 && !held && !m.deleted
      ? { attachments: m.attachments }
      : {}),
    ...(m.shared_ref && !m.deleted ? { shared_ref: m.shared_ref } : {}),
    reply_to_id: m.reply_to_id ?? null,
    ...(quoteOf(store, m, held) ? { reply_to: quoteOf(store, m, held)! } : {}),
    ...(m.my_reaction ? { my_reaction: m.my_reaction } : {}),
    created_at: new Date(m.created_at).toISOString(),
    deleted: m.deleted,
  };
}

export function listMessages(
  store: MockStore,
  id: string,
  viewer: string,
  opts: { before?: string; after?: string; limit: number },
): { items: ChatMessage[]; next_cursor: string | null } {
  const c = mine(store, viewer, id);
  const all = visibleMessages(store, id);
  if (opts.after) {
    const at = all.findIndex((m) => m.id === opts.after);
    const items = (at < 0 ? all : all.slice(at + 1)).slice(0, opts.limit);
    return {
      items: items.map((m) => messageView(store, m, c)),
      next_cursor: null,
    };
  }
  const end = opts.before
    ? all.findIndex((m) => m.id === opts.before)
    : all.length;
  const upto = end < 0 ? all.length : end;
  const newestFirst = all.slice(0, upto).reverse();
  const page = newestFirst.slice(0, opts.limit);
  return {
    items: page.map((m) => messageView(store, m, c)),
    next_cursor: newestFirst.length > opts.limit ? page.at(-1)!.id : null,
  };
}

const SCRIPTED_REPLIES = [
  "Thanks, I will check and get back to you.",
  "Lovely, that works for me.",
  "Sounds good, talk soon.",
];

export function sendMessage(
  store: MockStore,
  id: string,
  viewer: string,
  input: MessageCreate,
): ChatMessage {
  const c = mine(store, viewer, id);
  const me = viewerMember(c)!;
  if (me.state === "left" || me.state === "removed") {
    throw new MockApiError(
      "messaging_unavailable",
      "You can't message this conversation",
      409,
    );
  }
  const mediaIds = input.media_ids ?? (input.media_id ? [input.media_id] : []);
  if (input.kind === "image") {
    if (
      mediaIds.length === 0 ||
      mediaIds.length > 10 ||
      new Set(mediaIds).size !== mediaIds.length
    ) {
      throw new MockApiError(
        "validation_failed",
        "A message carries 1 to 10 photos, each once",
        422,
      );
    }
    for (const mediaId of mediaIds) store.getMedia(mediaId);
  }
  if (input.reply_to_id) {
    const target = store.chat.messages.find(
      (m) => m.id === input.reply_to_id && m.conversation_id === id,
    );
    if (!target) {
      throw new MockApiError(
        "validation_failed",
        "You can only reply to a message in this conversation",
        422,
      );
    }
  }
  if (input.kind === "text") {
    const body = (input.body ?? "").trim();
    if (!body || body.length > 1000) {
      throw new MockApiError(
        "validation_failed",
        "A message is 1 to 1000 characters",
        422,
      );
    }
  }
  const sentBefore = store.chat.messages.some(
    (m) => m.conversation_id === id && m.sender === VIEWER && !m.deleted,
  );
  if (c.request_sent && sentBefore) {
    throw new MockApiError(
      "request_pending",
      "Waiting for them to accept",
      409,
    );
  }
  if (c.incoming_request) {
    // A reply by the recipient accepts the request.
    c.incoming_request = false;
  }
  c.declined = false;
  const at = now();
  const row: MsgRow = {
    id: `msg-${id}-${++msgSeq}-${at.toString(36)}`,
    conversation_id: id,
    sender: VIEWER,
    kind: input.kind,
    body: input.body?.trim() || null,
    ...(input.kind === "image"
      ? {
          image_url: `/api/mock/v1/media/${mediaIds[0]}`,
          attachments: mediaIds.map((mediaId) => ({
            id: mediaId,
            url: `/api/mock/v1/media/${mediaId}`,
          })),
        }
      : {}),
    ...(input.shared_ref
      ? { shared_ref: { ...input.shared_ref, available: true } }
      : {}),
    reply_to_id: input.reply_to_id ?? null,
    created_at: at,
    visible_at: at,
    deleted: false,
  };
  store.chat.messages.push(row);
  store.chat.typing.delete(id);
  // The scripted counterparty answers a direct chat after a typing pulse.
  if (c.kind === "direct" && !c.request_sent) {
    const other = c.members.find((m) => m.username !== VIEWER)!;
    const reply = msg(
      id,
      other.username,
      0,
      SCRIPTED_REPLIES[store.chat.messages.length % SCRIPTED_REPLIES.length]!,
    );
    reply.created_at = at + REPLY_DELAY_MS;
    reply.visible_at = at + REPLY_DELAY_MS;
    store.chat.messages.push(reply);
    c.unread = 0;
  }
  return messageView(store, row, c);
}

export function deleteMessage(
  store: MockStore,
  id: string,
  messageId: string,
  viewer: string,
): void {
  mine(store, viewer, id);
  const m = store.chat.messages.find(
    (x) => x.id === messageId && x.conversation_id === id,
  );
  if (!m || m.sender !== VIEWER) {
    throw new MockApiError("not_found", "Message not found", 404);
  }
  m.deleted = true;
  m.body = null;
  delete m.image_url;
  delete m.attachments;
  delete m.shared_ref;
}

/** PUT or DELETE .../messages/{id}/reaction: the viewer's one reaction. */
export function setReaction(
  store: MockStore,
  id: string,
  messageId: string,
  viewer: string,
  emoji: string | null,
): void {
  mine(store, viewer, id);
  const m = store.chat.messages.find(
    (x) => x.id === messageId && x.conversation_id === id,
  );
  if (!m || m.deleted) {
    throw new MockApiError("not_found", "Message not found", 404);
  }
  if (emoji === null) delete m.my_reaction;
  else m.my_reaction = emoji;
}

export function markRead(store: MockStore, id: string, viewer: string): void {
  mine(store, viewer, id).unread = 0;
}

// -- requests ----------------------------------------------------------------

export function acceptRequest(
  store: MockStore,
  id: string,
  viewer: string,
): Conversation {
  const c = mine(store, viewer, id);
  if (!c.incoming_request) {
    throw new MockApiError("not_found", "Request not found", 404);
  }
  c.incoming_request = false;
  return conversationView(store, id, viewer);
}

export function declineRequest(
  store: MockStore,
  id: string,
  viewer: string,
): void {
  const c = mine(store, viewer, id);
  if (!c.incoming_request) {
    throw new MockApiError("not_found", "Request not found", 404);
  }
  c.declined = true;
}

// -- groups ------------------------------------------------------------------

export function addMembers(
  store: MockStore,
  id: string,
  viewer: string,
  usernames: string[],
): Conversation {
  const c = mine(store, viewer, id);
  if (c.kind !== "group" || viewerMember(c)!.role !== "owner") {
    throw new MockApiError("forbidden", "Only the owner can add people", 403);
  }
  const clean = usernames.map((m) => usernameOf(store, m));
  const active = c.members.filter((m) => m.state === "active").length;
  if (active + clean.length > MAX_MEMBERS) {
    throw new MockApiError(
      "conversation_full",
      "A group holds up to 32 people",
      409,
    );
  }
  for (const u of clean) {
    refOf(store, u);
    const existing = c.members.find((m) => m.username === u);
    if (existing) existing.state = "active";
    else c.members.push({ username: u, role: "member", state: "active" });
    store.chat.messages.push(
      msg(id, null, 0, `${refOf(store, u).display_name} joined the group`, {
        kind: "system",
      }),
    );
  }
  return conversationView(store, id, viewer);
}

export function removeMember(
  store: MockStore,
  id: string,
  viewer: string,
  username: string,
): void {
  const c = mine(store, viewer, id);
  if (c.kind !== "group") {
    throw new MockApiError("not_found", "Group not found", 404);
  }
  const target = usernameOf(store, username);
  const m = c.members.find((x) => x.username === target);
  if (!m) throw new MockApiError("not_found", "Member not found", 404);
  const leaving = target === VIEWER;
  if (!leaving && viewerMember(c)!.role !== "owner") {
    throw new MockApiError(
      "forbidden",
      "Only the owner can remove people",
      403,
    );
  }
  m.state = leaving ? "left" : "removed";
  const name = refOf(store, target).display_name;
  store.chat.messages.push(
    msg(id, null, 0, leaving ? "You left the group" : `${name} was removed`, {
      kind: "system",
    }),
  );
}

export function fileMessageReport(
  store: MockStore,
  subjectKind: string,
  subjectId: string,
): void {
  store.chat.reports.push({ subject_kind: subjectKind, subject_id: subjectId });
}
