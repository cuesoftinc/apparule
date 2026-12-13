"use client";

// Order-thread controller (B3 detail, MI-17/MI-18): messages, optimistic
// send with rollback, and the counterparty "responding…" indicator — the
// mock scripts one auto-reply per thread; the controller holds it back
// behind a typing pulse before revealing it.
import { useCallback, useEffect, useRef, useState } from "react";
import type { ThreadMessage } from "@/models";
import { quoteFor } from "@/lib/thread-quote";
import { messagesRepo } from "@/models/repositories/messages-repo";
import { ordersRepo } from "@/models/repositories/orders-repo";
import { useMorePages } from "./use-more-pages";
import {
  pollEvery,
  useRealtimeConnected,
  useRealtimeFrames,
} from "./use-realtime";

/** The thread rereads this often while the socket is down. */
const THREAD_POLL_MS = 5_000;
/** Pages read in one reread; a thread longer than this catches up as it is scrolled. */
const SYNC_PAGES = 10;

const TYPING_MS = 1600;

export interface OutgoingMessage extends ThreadMessage {
  state: "sending" | "starting" | "sent" | "failed";
}

/** What a send was made of, kept so a failed one can be sent again whole. */
interface Draft {
  body: string;
  photos: File[];
  replyToId?: string;
}

export function useThread(
  orderId: string,
  viewerPartyId: string | null,
  onSendRefused?: (error: unknown) => void,
) {
  const [messages, setMessages] = useState<OutgoingMessage[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [typing, setTyping] = useState(false);
  const typingTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  // Server ids already shown — written only in async callbacks (lint-safe);
  // `send` diffs against it to spot the scripted counterparty reply.
  const knownIds = useRef<Set<string>>(new Set());
  const messagesRef = useRef<OutgoingMessage[]>([]);
  // The thread answers oldest first, so the next pages follow the last message.
  const more = useMorePages<ThreadMessage>(
    (cursor) => ordersRepo.messages(orderId, cursor),
    (page) => {
      for (const m of page) knownIds.current.add(m.id);
      setMessages((prev) => [
        ...prev,
        ...page
          .filter((m) => !prev.some((p) => p.id === m.id))
          .map((m) => ({ ...m, state: "sent" as const })),
      ]);
    },
  );
  const { start: startMore } = more;
  const connected = useRealtimeConnected();
  const refused = useRef(onSendRefused);
  useEffect(() => {
    refused.current = onSendRefused;
  });
  useEffect(() => {
    messagesRef.current = messages;
  }, [messages]);

  useEffect(() => {
    let cancelled = false;
    ordersRepo.messages(orderId).then(
      (page) => {
        if (cancelled) return;
        knownIds.current = new Set(page.items.map((m) => m.id));
        setMessages(page.items.map((m) => ({ ...m, state: "sent" })));
        startMore(page.next_cursor);
        setError(false);
        setLoading(false);
      },
      () => {
        if (cancelled) return;
        setError(true);
        setLoading(false);
      },
    );
    return () => {
      cancelled = true;
      if (typingTimer.current) clearTimeout(typingTimer.current);
    };
  }, [orderId, attempt, startMore]);

  /** Adds the messages the other party sent since the thread was read. */
  const syncIncoming = useCallback(async () => {
    let page = await ordersRepo.messages(orderId);
    let items = page.items;
    for (let n = 0; page.next_cursor && n < SYNC_PAGES; n++) {
      page = await ordersRepo.messages(orderId, page.next_cursor);
      items = [...items, ...page.items];
    }
    const fresh = items.filter((m) => !knownIds.current.has(m.id));
    if (fresh.length === 0) return;
    for (const m of fresh) knownIds.current.add(m.id);
    setMessages((prev) => [
      ...prev,
      ...fresh
        .filter((m) => !prev.some((p) => p.id === m.id))
        .map((m) => ({ ...m, state: "sent" as const })),
    ]);
  }, [orderId]);

  // A socket ping for this order rereads it at once; the poll is the fallback
  // while the socket is down and the safety net while it is up.
  useRealtimeFrames((frame) => {
    if (frame.t === "inbox.updated" && frame.conversation_id === orderId) {
      void syncIncoming().catch(() => undefined);
    }
  });
  const readable = !loading && !error;
  useEffect(() => {
    if (!readable) return;
    const timer = setInterval(
      () => void syncIncoming().catch(() => undefined),
      pollEvery(connected, THREAD_POLL_MS),
    );
    return () => clearInterval(timer);
  }, [readable, connected, syncIncoming]);

  /** Read the thread again after a failed first read. */
  const reload = useCallback(() => {
    setLoading(true);
    setError(false);
    setAttempt((n) => n + 1);
  }, []);

  const drafts = useRef<Map<string, Draft>>(new Map());

  const send = useCallback(
    async (
      body: string,
      photos: File[] = [],
      replyTo?: ThreadMessage | null,
    ) => {
      const draft: Draft = { body, photos, replyToId: replyTo?.id };
      const optimistic: OutgoingMessage = {
        id: `optimistic-${Date.now()}`,
        request_id: orderId,
        author_id: viewerPartyId ?? "me",
        body,
        image_url: null,
        ...(photos.length > 0
          ? {
              attachments: photos.map((file, i) => ({
                id: `optimistic-photo-${i}`,
                url:
                  typeof URL.createObjectURL === "function"
                    ? URL.createObjectURL(file)
                    : "",
              })),
            }
          : {}),
        reply_to_id: replyTo?.id ?? null,
        ...(replyTo ? { reply_to: quoteFor(replyTo) } : {}),
        state: "sending",
        created_at: new Date().toISOString(),
      };
      drafts.current.set(optimistic.id, draft);
      setMessages((prev) => [...prev, optimistic]);
      try {
        const mediaIds =
          photos.length > 0
            ? await messagesRepo.uploadPhotos(
                orderId,
                photos,
                () =>
                  setMessages((prev) =>
                    prev.map((m) =>
                      m.id === optimistic.id ? { ...m, state: "starting" } : m,
                    ),
                  ),
                "requests",
              )
            : [];
        const saved = await ordersRepo.sendMessage(orderId, {
          body,
          mediaIds,
          replyToId: replyTo?.id,
        });
        drafts.current.delete(optimistic.id);
        optimistic.attachments?.forEach(
          (a) => a.url && URL.revokeObjectURL?.(a.url),
        );
        setMessages((prev) =>
          prev.map((m) =>
            m.id === optimistic.id ? { ...saved, state: "sent" } : m,
          ),
        );
        // Unseen counterparty replies (the mock's scripted auto-reply) —
        // reveal after the MI-17 pulse.
        knownIds.current.add(saved.id);
        const page = await ordersRepo.messages(orderId);
        const incoming = page.items.filter(
          (m) => !knownIds.current.has(m.id) && m.author_id !== saved.author_id,
        );
        if (incoming.length > 0) {
          for (const m of incoming) knownIds.current.add(m.id);
          setTyping(true);
          typingTimer.current = setTimeout(() => {
            setTyping(false);
            setMessages((prev) => [
              ...prev,
              ...incoming
                .filter((m) => !prev.some((p) => p.id === m.id))
                .map((m) => ({ ...m, state: "sent" as const })),
            ]);
          }, TYPING_MS);
        }
      } catch (e) {
        refused.current?.(e);
        setMessages((prev) =>
          prev.map((m) =>
            m.id === optimistic.id ? { ...m, state: "failed" } : m,
          ),
        );
      }
    },
    [orderId, viewerPartyId],
  );

  const retry = useCallback(
    (failed: OutgoingMessage) => {
      const draft = drafts.current.get(failed.id);
      drafts.current.delete(failed.id);
      setMessages((prev) => prev.filter((m) => m.id !== failed.id));
      const replyTo = draft?.replyToId
        ? (messagesRef.current.find((m) => m.id === draft.replyToId) ?? null)
        : null;
      return send(draft?.body ?? failed.body, draft?.photos ?? [], replyTo);
    },
    [send],
  );

  return { messages, loading, error, reload, typing, send, retry, more };
}
