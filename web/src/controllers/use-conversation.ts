"use client";

// Conversation controller (DM3 to DM7): the thread, optimistic send with
// rollback and retry (MI-18, SI-3), a refresh on every socket ping (every 5 s
// while the socket is down) while the thread is open, typing frames, request answers and the group's members and mute. Messages the
// client has already seen are kept, so a failed refresh shows "the messages
// we saved" beside a banner instead of an empty screen.
import { useCallback, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import type { ChatMessage, Conversation } from "@/models";
import { messagesRepo } from "@/models/repositories/messages-repo";
import { realtime } from "@/lib/realtime";
import { INBOX_REFRESH_EVENT } from "./use-inbox";
import {
  pollEvery,
  useRealtimeConnected,
  useRealtimeFrames,
} from "./use-realtime";

export const THREAD_POLL_MS = 5_000;
/** The scripted counterparty reply lands after a typing pulse (SI-3). */
const REPLY_CHECK_MS = 1_900;
const TYPING_CHECK_MS = 250;
/** Someone who sent no typing frame for this long is no longer typing. */
const TYPING_EXPIRES_MS = 5_000;
/** Our own typing frame goes out at most this often. */
const TYPING_SEND_GAP_MS = 3_000;

const saved = new Map<
  string,
  { conversation: Conversation; messages: ChatMessage[] }
>();

export type SendState = "sending" | "starting" | "sent" | "failed";
export type SendResult = "sent" | "failed" | "request_pending";

export interface ChatEntry {
  message: ChatMessage;
  state: SendState;
  mine: boolean;
}

interface Pending {
  key: string;
  body: string;
  /** The photos going with it; their previews show while it sends. */
  files: File[];
  previews: string[];
  reply_to_id: string | null;
  created_at: string;
  state: "sending" | "starting" | "failed";
}

function refreshInbox() {
  if (typeof window !== "undefined") {
    window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
  }
}

function previewOf(file: File): string {
  return typeof URL.createObjectURL === "function"
    ? URL.createObjectURL(file)
    : "";
}

function newKey(): string {
  return typeof crypto !== "undefined" && "randomUUID" in crypto
    ? crypto.randomUUID()
    : `k-${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

export function useConversation(
  id: string,
  viewerId: string | null,
  onSendRefused?: (error: unknown) => void,
) {
  const [conversation, setConversation] = useState<Conversation | null>(null);
  const [latest, setLatest] = useState<ChatMessage[]>([]);
  const [older, setOlder] = useState<ChatMessage[]>([]);
  const [before, setBefore] = useState<string | null>(null);
  const [earlier, setEarlier] = useState<"idle" | "loading" | "failed">("idle");
  const earlierBusy = useRef(false);
  const [loaded, setLoaded] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);
  const [gone, setGone] = useState(false);
  const [stale, setStale] = useState(false);
  const [pending, setPending] = useState<Pending[]>([]);
  const [reactions, setReactions] = useState<Record<string, string>>({});
  const reactionsRef = useRef(reactions);
  useEffect(() => {
    reactionsRef.current = reactions;
  }, [reactions]);
  const refused = useRef(onSendRefused);
  useEffect(() => {
    refused.current = onSendRefused;
  });
  const readUpTo = useRef<string | null>(null);
  const everLoaded = useRef(false);
  const connected = useRealtimeConnected();
  const [typers, setTypers] = useState<Record<string, true>>({});
  const typingTimers = useRef<Record<string, ReturnType<typeof setTimeout>>>(
    {},
  );
  const typedAt = useRef(0);
  const replyChecks = useRef<ReturnType<typeof setTimeout>[]>([]);

  const load = useCallback(
    () =>
      Promise.all([messagesRepo.get(id), messagesRepo.messages(id)]).then(
        ([conv, page]) => {
          const messages = [...page.items].reverse();
          saved.set(id, { conversation: conv, messages });
          setConversation(conv);
          setLatest(messages);
          setReactions((prev) => {
            const next = { ...prev };
            for (const m of messages) {
              if (m.my_reaction) next[m.id] = m.my_reaction;
              else if (m.my_reaction === null || m.my_reaction === undefined)
                delete next[m.id];
            }
            return next;
          });
          if (!everLoaded.current) {
            everLoaded.current = true;
            setBefore(page.next_cursor);
          }
          setLoaded(true);
          setLoadFailed(false);
          setStale(false);
          const last = messages.at(-1);
          if (last && last.id !== readUpTo.current) {
            readUpTo.current = last.id;
            if (last.sender?.id !== viewerId) {
              messagesRepo
                .markRead(id, last.id)
                .then(refreshInbox, () => undefined);
            }
          }
        },
        (error: unknown) => {
          const keep = saved.get(id);
          if (keep) {
            setConversation((prev) => prev ?? keep.conversation);
            setLatest((prev) => (prev.length > 0 ? prev : keep.messages));
            setLoaded(true);
            setStale(true);
          } else {
            // A chat the API no longer shows this person is gone, not a failed read.
            setGone(
              error instanceof ApiError &&
                (error.status === 404 || error.status === 403),
            );
            setLoadFailed(true);
          }
        },
      ),
    [id, viewerId],
  );

  useEffect(() => {
    void load();
    const timer = setInterval(
      () => void load(),
      pollEvery(connected, THREAD_POLL_MS),
    );
    return () => {
      clearInterval(timer);
      replyChecks.current.forEach(clearTimeout);
    };
  }, [load, connected]);

  useEffect(() => {
    const timers = typingTimers.current;
    return () => Object.values(timers).forEach(clearTimeout);
  }, []);

  useRealtimeFrames((frame) => {
    if (frame.conversation_id !== id) return;
    if (frame.t === "inbox.updated") {
      void load();
    } else if (frame.t === "typing" && frame.account_id) {
      const who = frame.account_id;
      // Each frame restarts the sender's clock; quiet for a while clears it.
      clearTimeout(typingTimers.current[who]);
      setTypers((prev) => ({ ...prev, [who]: true }));
      typingTimers.current[who] = setTimeout(() => {
        setTypers((prev) => {
          const next = { ...prev };
          delete next[who];
          return next;
        });
      }, TYPING_EXPIRES_MS);
    }
  });

  /** The composer calls this on each keystroke; one typing frame goes out every few seconds. */
  const notifyTyping = useCallback(() => {
    const now = Date.now();
    if (now - typedAt.current < TYPING_SEND_GAP_MS) return;
    if (realtime.send({ t: "typing", conversation_id: id })) {
      typedAt.current = now;
    }
  }, [id]);

  const reload = useCallback(() => {
    setLoaded(false);
    setLoadFailed(false);
    return load();
  }, [load]);

  const loadEarlier = useCallback(async () => {
    if (!before || earlierBusy.current) return;
    earlierBusy.current = true;
    setEarlier("loading");
    try {
      const page = await messagesRepo.messages(id, { before });
      setOlder((prev) => [
        ...[...page.items]
          .reverse()
          .filter((m) => !prev.some((p) => p.id === m.id)),
        ...prev,
      ]);
      setBefore(page.next_cursor);
      setEarlier("idle");
    } catch {
      setEarlier("failed");
    } finally {
      earlierBusy.current = false;
    }
  }, [id, before]);

  const submit = useCallback(
    async (entry: Pending): Promise<SendResult> => {
      try {
        const photos = entry.files.length > 0;
        const mediaIds = photos
          ? await messagesRepo.uploadPhotos(id, entry.files, () =>
              setPending((prev) =>
                prev.map((p) =>
                  p.key === entry.key
                    ? { ...p, state: "starting" as const }
                    : p,
                ),
              ),
            )
          : [];
        const sent = await messagesRepo.send(
          id,
          {
            kind: photos ? "image" : "text",
            ...(entry.body ? { body: entry.body } : {}),
            ...(photos ? { media_ids: mediaIds } : {}),
            ...(entry.reply_to_id ? { reply_to_id: entry.reply_to_id } : {}),
          },
          entry.key,
        );
        entry.previews.forEach((url) => url && URL.revokeObjectURL(url));
        setPending((prev) => prev.filter((p) => p.key !== entry.key));
        setLatest((prev) =>
          prev.some((m) => m.id === sent.id) ? prev : [...prev, sent],
        );
        refreshInbox();
        // One look just after the send (the other side is typing), one after
        // the scripted reply lands.
        replyChecks.current.forEach(clearTimeout);
        replyChecks.current = [
          setTimeout(() => void load(), TYPING_CHECK_MS),
          setTimeout(() => void load(), REPLY_CHECK_MS),
        ];
        return "sent";
      } catch (e) {
        if (e instanceof ApiError && e.code === "request_pending") {
          setPending((prev) => prev.filter((p) => p.key !== entry.key));
          return "request_pending";
        }
        refused.current?.(e);
        setPending((prev) =>
          prev.map((p) =>
            p.key === entry.key ? { ...p, state: "failed" as const } : p,
          ),
        );
        return "failed";
      }
    },
    [id, load],
  );

  const send = useCallback(
    (
      body: string,
      replyToId?: string | null,
      files: File[] = [],
    ): Promise<SendResult> => {
      const text = body.trim();
      if (!text && files.length === 0)
        return Promise.resolve("failed" as const);
      const entry: Pending = {
        key: newKey(),
        body: text,
        files,
        previews: files.map(previewOf),
        reply_to_id: replyToId ?? null,
        created_at: new Date().toISOString(),
        state: "sending",
      };
      setPending((prev) => [...prev, entry]);
      return submit(entry);
    },
    [submit],
  );

  const retry = useCallback(
    (key: string): Promise<SendResult> => {
      const entry = pending.find((p) => p.key === key);
      if (!entry) return Promise.resolve("failed" as const);
      const again: Pending = { ...entry, state: "sending" };
      setPending((prev) => prev.map((p) => (p.key === key ? again : p)));
      return submit(again);
    },
    [pending, submit],
  );

  const removeMessage = useCallback(
    async (messageId: string) => {
      await messagesRepo.deleteMessage(id, messageId);
      const tombstone = (m: ChatMessage): ChatMessage =>
        m.id === messageId
          ? {
              ...m,
              deleted: true,
              body: null,
              image_url: undefined,
              attachments: undefined,
              reply_to: undefined,
              shared_ref: undefined,
            }
          : m;
      setLatest((prev) => prev.map(tombstone));
      setOlder((prev) => prev.map(tombstone));
      refreshInbox();
    },
    [id],
  );

  // A reaction is saved at once and put back when the API refuses it.
  const react = useCallback(
    (messageId: string, emoji: string) => {
      const had = reactionsRef.current[messageId];
      const removing = had === emoji;
      setReactions((prev) => {
        const next = { ...prev };
        if (removing) delete next[messageId];
        else next[messageId] = emoji;
        return next;
      });
      const saved = removing
        ? messagesRepo.unreact(id, messageId)
        : messagesRepo.react(id, messageId, emoji);
      saved.catch(() =>
        setReactions((prev) => {
          const next = { ...prev };
          if (had === undefined) delete next[messageId];
          else next[messageId] = had;
          return next;
        }),
      );
    },
    [id],
  );

  const accept = useCallback(async () => {
    const conv = await messagesRepo.accept(id);
    setConversation(conv);
    refreshInbox();
  }, [id]);

  const decline = useCallback(async () => {
    await messagesRepo.decline(id);
    refreshInbox();
  }, [id]);

  const setMuted = useCallback(
    async (muted: boolean) => {
      const until = muted
        ? new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString()
        : null;
      setConversation((prev) =>
        prev ? { ...prev, muted_until: until } : prev,
      );
      try {
        setConversation(await messagesRepo.patch(id, { muted_until: until }));
        refreshInbox();
      } catch (e) {
        await load();
        throw e;
      }
    },
    [id, load],
  );

  const addMembers = useCallback(
    async (accountIds: string[]) => {
      setConversation(await messagesRepo.addMembers(id, accountIds));
      await load();
      refreshInbox();
    },
    [id, load],
  );

  const removeMember = useCallback(
    async (accountId: string) => {
      await messagesRepo.removeMember(id, accountId);
      await load();
      refreshInbox();
    },
    [id, load],
  );

  const server = [...older, ...latest];
  const entries: ChatEntry[] = [
    ...server.map((message) => ({
      message,
      state: "sent" as const,
      mine: message.sender?.id === viewerId,
    })),
    ...pending.map((p) => ({
      message: {
        id: p.key,
        conversation_id: id,
        kind: p.files.length > 0 ? ("image" as const) : ("text" as const),
        body: p.body || null,
        ...(p.previews.length > 0 && p.previews[0]
          ? {
              image_url: p.previews[0],
              attachments: p.previews.map((url, i) => ({
                id: `${p.key}-${i}`,
                url,
              })),
            }
          : {}),
        reply_to_id: p.reply_to_id,
        created_at: p.created_at,
        deleted: false,
      },
      state: p.state,
      mine: true,
    })),
  ];

  return {
    conversation,
    entries,
    loading: !loaded && !loadFailed,
    failed: loadFailed && !loaded,
    gone: gone && loadFailed && !loaded,
    stale,
    typing:
      (conversation?.typing?.length ?? 0) > 0 || Object.keys(typers).length > 0,
    notifyTyping,
    reactions,
    hasEarlier: before !== null,
    earlier,
    reload,
    loadEarlier,
    send,
    retry,
    removeMessage,
    react,
    accept,
    decline,
    setMuted,
    addMembers,
    removeMember,
  };
}
