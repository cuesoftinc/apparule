/**
 * The frames of api.md §2.5. Every frame is a pointer: ids, a status, a count,
 * never a message body. What arrives from Redis is copied field by field, so a
 * stray field in a published frame never reaches a socket.
 */

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isId = (v: unknown): v is string =>
  typeof v === "string" && UUID.test(v);

export type Frame = Record<string, string | number>;

const str = (v: unknown, max = 64): string | undefined =>
  typeof v === "string" && v.length > 0 && v.length <= max ? v : undefined;
const num = (v: unknown): number | undefined =>
  typeof v === "number" && Number.isFinite(v) ? v : undefined;

export type Kind = "account" | "live";

/** A frame from the account channel or a live room's channel, or undefined when it is not one of ours. */
export const outbound = (
  kind: Kind,
  channelId: string,
  raw: string,
): Frame | undefined => {
  let f: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return undefined;
    f = parsed as Record<string, unknown>;
  } catch {
    return undefined;
  }
  if (kind === "account") {
    switch (f.t) {
      case "inbox.updated":
        if (isId(f.conversation_id) && isId(f.message_id)) {
          return {
            t: "inbox.updated",
            conversation_id: f.conversation_id,
            message_id: f.message_id,
          };
        }
        return undefined;
      case "typing":
        if (isId(f.conversation_id) && isId(f.account_id)) {
          return {
            t: "typing",
            conversation_id: f.conversation_id,
            account_id: f.account_id,
          };
        }
        return undefined;
      case "rooms.recheck":
        return { t: "rooms.recheck" };
      case "goodbye": {
        const reason = str(f.reason);
        if (
          reason === "ticket_expired" ||
          reason === "replaced" ||
          reason === "blocked"
        ) {
          return { t: "goodbye", reason };
        }
        return undefined;
      }
    }
    return undefined;
  }
  if (f.live_id !== channelId) return undefined;
  switch (f.t) {
    case "live.state": {
      const status = str(f.status, 32);
      const viewers = num(f.viewers);
      if (!status || viewers === undefined) return undefined;
      return { t: "live.state", live_id: channelId, status, viewers };
    }
    case "live.comments":
      return { t: "live.comments", live_id: channelId };
    case "live.hearts": {
      const count = num(f.count);
      if (count === undefined || count < 1) return undefined;
      return { t: "live.hearts", live_id: channelId, count };
    }
    case "live.look":
      return isId(f.look_id)
        ? { t: "live.look", live_id: channelId, look_id: f.look_id }
        : undefined;
  }
  return undefined;
};

export type Inbound =
  | { t: "typing"; conversation_id: string }
  | { t: "subscribe"; live_id: string }
  | { t: "unsubscribe"; live_id: string }
  | { t: "hearts"; live_id: string; count: number };

export const MAX_HEARTS = 20;

/** A client frame, or undefined when it is not valid. Hearts are clamped to 1..20. */
export const inbound = (raw: string): Inbound | undefined => {
  let f: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return undefined;
    f = parsed as Record<string, unknown>;
  } catch {
    return undefined;
  }
  switch (f.t) {
    case "typing":
      return isId(f.conversation_id)
        ? { t: "typing", conversation_id: f.conversation_id }
        : undefined;
    case "subscribe":
    case "unsubscribe":
      return isId(f.live_id) ? { t: f.t, live_id: f.live_id } : undefined;
    case "hearts": {
      if (!isId(f.live_id)) return undefined;
      const n = f.count === undefined ? 1 : num(f.count);
      if (n === undefined) return undefined;
      return {
        t: "hearts",
        live_id: f.live_id,
        count: Math.max(1, Math.min(MAX_HEARTS, Math.floor(n))),
      };
    }
  }
  return undefined;
};
