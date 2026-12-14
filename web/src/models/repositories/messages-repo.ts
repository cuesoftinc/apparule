// Messages repository — api.md §2.8: inbox, recipients, conversations,
// messages, request answers, group members. The only layer that talks to the
// network for the Messages screens.
import { ApiError, apiFetch, type Page } from "@/lib/api";
import { env } from "@/config/env";
import {
  pollUntil,
  throughColdStart,
  uploadWithTicket,
  type UploadTicket,
} from "./upload";
import type {
  ChatMessage,
  Conversation,
  ConversationCreate,
  InboxItem,
  MessageCreate,
  Recipient,
  UnreadCounts,
} from "../entities/messages";

interface AttachmentBatch {
  id: string;
  status: "awaiting_upload" | "ready" | "in_review" | "refused";
  items: { id: string; url: string }[];
  upload?: UploadTicket;
}

export type InboxFolder = "primary" | "requests";

const enc = encodeURIComponent;

export const messagesRepo = {
  /** GET /v1/inbox?folder= — conversations and order threads, newest first. */
  inbox: (folder: InboxFolder, cursor?: string) =>
    apiFetch<Page<InboxItem>>(
      `/v1/inbox?folder=${folder}${cursor ? `&cursor=${enc(cursor)}` : ""}`,
    ),

  /** GET /v1/inbox/unread — the badge and the Requests dot. */
  unread: () => apiFetch<UnreadCounts>("/v1/inbox/unread"),

  /** GET /v1/inbox/recipients?q= — empty q lists the people you follow. */
  recipients: (q: string) =>
    apiFetch<Page<Recipient>>(
      `/v1/inbox/recipients${q.trim() ? `?q=${enc(q.trim())}` : ""}`,
    ),

  /** POST /v1/conversations — direct (idempotent by pair) or a group. */
  create: (input: ConversationCreate) =>
    apiFetch<Conversation>("/v1/conversations", {
      method: "POST",
      json: input,
    }),

  /** GET /v1/conversations/{id} */
  get: (id: string) => apiFetch<Conversation>(`/v1/conversations/${enc(id)}`),

  /** PATCH /v1/conversations/{id} — rename (owner) or mute. */
  patch: (id: string, input: { title?: string; muted_until?: string | null }) =>
    apiFetch<Conversation>(`/v1/conversations/${enc(id)}`, {
      method: "PATCH",
      json: input,
    }),

  /** GET /v1/conversations/{id}/messages — before pages older, newest first. */
  messages: (id: string, params: { before?: string; limit?: number } = {}) => {
    const q = new URLSearchParams();
    if (params.before) q.set("before", params.before);
    if (params.limit) q.set("limit", String(params.limit));
    const qs = q.toString();
    return apiFetch<Page<ChatMessage>>(
      `/v1/conversations/${enc(id)}/messages${qs ? `?${qs}` : ""}`,
    );
  },

  /** POST /v1/conversations/{id}/messages — the key is the client message id. */
  send: (id: string, input: MessageCreate, key: string) =>
    apiFetch<ChatMessage>(`/v1/conversations/${enc(id)}/messages`, {
      method: "POST",
      json: input,
      headers: { "Idempotency-Key": key },
    }),

  /**
   * Uploads photos for one message and returns their ids in order. Real
   * backend: reserve an attachment ticket for the conversation, send the
   * files to api/uploads, poll until the gate has stored them. TEST_MODE:
   * the mock's object-storage stand-in takes each file.
   */
  uploadPhotos: async (
    id: string,
    files: File[],
    onSafetyCheckStarting?: () => void,
    /** An order thread takes its photos through the order's own ticket. */
    scope: "conversations" | "requests" = "conversations",
  ): Promise<string[]> => {
    if (env.testMode) {
      const ids: string[] = [];
      for (const file of files) {
        const form = new FormData();
        form.set("image", file);
        form.set("kind", "post");
        const up = await apiFetch<{ id: string }>("/v1/media", {
          method: "POST",
          body: form,
        });
        ids.push(up.id);
      }
      return ids;
    }
    const batch = await apiFetch<AttachmentBatch>(
      `/v1/${scope}/${enc(id)}/attachments/tickets`,
      { method: "POST", json: { count: files.length } },
    );
    const upload = batch.upload!;
    const field = upload.fields[0] ?? "images";
    await throughColdStart(
      (sent) =>
        uploadWithTicket(
          upload,
          files.map((f) => [field, f]),
          sent,
        ),
      onSafetyCheckStarting,
    );
    const ready = await pollUntil(
      () => apiFetch<AttachmentBatch>(`/v1/media/batches/${batch.id}`),
      (b) => b.status === "ready",
      { intervalMs: 1000, timeoutMs: 60_000 },
    );
    if (ready.items.length !== files.length) {
      throw new ApiError("upload_failed", "The photos didn't upload", 503);
    }
    return ready.items.map((item) => item.id);
  },

  /** DELETE /v1/conversations/{id}/messages/{mid} — delete for everyone. */
  deleteMessage: (id: string, messageId: string) =>
    apiFetch<void>(`/v1/conversations/${enc(id)}/messages/${enc(messageId)}`, {
      method: "DELETE",
    }),

  /** PUT /v1/conversations/{id}/messages/{mid}/reaction — the viewer's one reaction. */
  react: (id: string, messageId: string, emoji: string) =>
    apiFetch<void>(
      `/v1/conversations/${enc(id)}/messages/${enc(messageId)}/reaction`,
      { method: "PUT", json: { emoji } },
    ),

  /** DELETE /v1/conversations/{id}/messages/{mid}/reaction — takes it back. */
  unreact: (id: string, messageId: string) =>
    apiFetch<void>(
      `/v1/conversations/${enc(id)}/messages/${enc(messageId)}/reaction`,
      { method: "DELETE" },
    ),

  /** POST /v1/conversations/{id}/read — the monotonic read marker. */
  markRead: (id: string, messageId: string) =>
    apiFetch<void>(`/v1/conversations/${enc(id)}/read`, {
      method: "POST",
      json: { message_id: messageId },
    }),

  /** POST /v1/conversations/{id}/accept — the request moves to Primary. */
  accept: (id: string) =>
    apiFetch<Conversation>(`/v1/conversations/${enc(id)}/accept`, {
      method: "POST",
    }),

  /** POST /v1/conversations/{id}/decline — hides and mutes the sender 30 days. */
  decline: (id: string) =>
    apiFetch<void>(`/v1/conversations/${enc(id)}/decline`, { method: "POST" }),

  /** POST /v1/conversations/{id}/members — the owner adds people. */
  addMembers: (id: string, members: string[]) =>
    apiFetch<Conversation>(`/v1/conversations/${enc(id)}/members`, {
      method: "POST",
      json: { members },
    }),

  /** DELETE /v1/conversations/{id}/members/{account} — remove, or leave. */
  removeMember: (id: string, account: string) =>
    apiFetch<void>(`/v1/conversations/${enc(id)}/members/${enc(account)}`, {
      method: "DELETE",
    }),
};
