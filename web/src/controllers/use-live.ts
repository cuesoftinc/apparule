"use client";

// Live controllers (pages.md D-4, LV1 to LV5): the Runways home, the viewer's
// room, going live, the broadcast room and the summary. Views never fetch;
// each hook owns its load state and the mutations that change it.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import { useLoad } from "./use-load";

export type { Load } from "./use-load";
import {
  eventsRepo,
  fashionWeeksRepo,
  followRepo,
  liveRepo,
} from "@/models/repositories/live-repo";
import { keepPublisher, releasePublisher, whipPublish } from "@/lib/whip";
import { liveScaleRepo } from "@/models/repositories/live-scale-repo";
import { profilesRepo } from "@/models/repositories/profiles-repo";
import type { Post } from "@/models/entities/post";
import type {
  FashionWeek,
  LiveComment,
  LiveHome,
  LiveStream,
  LiveSummary,
} from "@/models/entities/live";
import { useOnBlockChange } from "./block-events";
import {
  pollEvery,
  useLiveRoom,
  useRealtimeConnected,
  useRealtimeFrames,
} from "./use-realtime";

/** How often a room reads the viewer count and the chat while the socket is down. */
export const ROOM_POLL_MS = 3000;

/** The host's room rereads this often while the socket is up, in case a ping was lost. */
export const HOST_SAFETY_POLL_MS = 10_000;
/** The host's room rereads this often while the socket is down, so the count and chat stay within a couple of seconds. */
export const HOST_FALLBACK_POLL_MS = 1_500;

export interface RunwaysData {
  home: LiveHome;
  weeks: FashionWeek[];
}

/** LV1: live now, upcoming, replays and the fashion weeks. */
export function useRunways() {
  const { state, reload } = useLoad<RunwaysData>(async () => {
    const [home, weeks] = await Promise.all([
      liveRepo.home(),
      fashionWeeksRepo.list().then(
        (res) => res.items,
        () => [] as FashionWeek[],
      ),
    ]);
    return { home, weeks };
  });
  // The post-block step: a blocked host's streams leave the board at once.
  useOnBlockChange(() => reload());
  return { state, reload };
}

export type ViewerPhase =
  | "loading"
  | "live"
  | "upcoming"
  | "ended"
  | "unavailable"
  | "ticket"
  | "error";

export interface ViewerState {
  phase: ViewerPhase;
  stream: LiveStream | null;
  comments: LiveComment[];
  reconnecting: boolean;
  offline: boolean;
  /** The event whose ticket opens a ticketed room (phase "ticket"). */
  ticketEventId?: string | null;
}

/** LV2: one room. Joins once, then reads the chat and the count every 3 s. */
export function useLiveViewer(id: string) {
  const [state, setState] = useState<ViewerState>({
    phase: "loading",
    stream: null,
    comments: [],
    reconnecting: false,
    offline: false,
  });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let alive = true;
    let seen: LiveStream | null = null;
    (async () => {
      try {
        const stream = await liveRepo.stream(id);
        seen = stream;
        if (!alive) return;
        if (stream.status === "scheduled" || stream.status === "preparing") {
          setState({
            phase: "upcoming",
            stream,
            comments: [],
            reconnecting: false,
            offline: false,
          });
          return;
        }
        if (stream.status !== "live") {
          setState({
            phase: "ended",
            stream,
            comments: [],
            reconnecting: false,
            offline: false,
          });
          return;
        }
        const [joined, page] = await Promise.all([
          liveRepo.join(id),
          liveRepo.comments(id).catch(() => ({ items: [] as LiveComment[] })),
        ]);
        if (!alive) return;
        setState({
          phase: "live",
          stream: {
            ...stream,
            playback: joined.playback,
            playback_kind: joined.playback_kind ?? stream.playback_kind,
            load: joined.load ?? stream.load,
          },
          comments: page.items,
          reconnecting: false,
          offline: false,
        });
      } catch (error) {
        if (!alive) return;
        if (
          error instanceof ApiError &&
          error.status === 403 &&
          error.details?.reason === "ticket_required"
        ) {
          setState({
            phase: "ticket",
            stream: seen,
            comments: [],
            reconnecting: false,
            offline: false,
            ticketEventId:
              typeof error.details.event_id === "string"
                ? error.details.event_id
                : (seen?.event_id ?? null),
          });
        } else if (error instanceof ApiError && error.status === 410) {
          setState((s) => ({ ...s, phase: "ended", reconnecting: false }));
        } else if (error instanceof ApiError && error.status === 404) {
          setState((s) => ({ ...s, phase: "unavailable" }));
        } else {
          setState((s) => ({
            ...s,
            phase: "error",
            offline: !(error instanceof ApiError),
          }));
        }
      }
    })();
    return () => {
      alive = false;
    };
  }, [id, attempt]);

  const live = state.phase === "live";
  // A crowded room asks clients to read the chat less often.
  const every = Math.max(
    ROOM_POLL_MS,
    state.stream?.load?.poll_comments_ms ?? 0,
  );
  const connected = useRealtimeConnected();
  const reread = useRef<(() => void) | null>(null);
  useLiveRoom(live ? id : null);
  useRealtimeFrames((frame) => {
    if (
      frame.live_id === id &&
      (frame.t === "live.state" ||
        frame.t === "live.comments" ||
        frame.t === "subscribed")
    ) {
      reread.current?.();
    }
  });
  useEffect(() => {
    if (!live) return;
    let alive = true;
    const tick = () => {
      Promise.all([liveRepo.stream(id), liveRepo.comments(id)]).then(
        ([stream, page]) => {
          if (!alive) return;
          setState((s) =>
            stream.status === "live"
              ? {
                  ...s,
                  stream: {
                    ...stream,
                    playback: s.stream?.playback,
                    playback_kind: s.stream?.playback_kind,
                  },
                  comments: page.items,
                  reconnecting: false,
                }
              : { ...s, phase: "ended", stream, reconnecting: false },
          );
        },
        (error: unknown) => {
          if (!alive) return;
          if (error instanceof ApiError && error.status === 410) {
            setState((s) => ({ ...s, phase: "ended" }));
          } else {
            setState((s) => ({ ...s, reconnecting: true }));
          }
        },
      );
    };
    reread.current = tick;
    const timer = setInterval(tick, pollEvery(connected, every));
    return () => {
      alive = false;
      reread.current = null;
      clearInterval(timer);
    };
  }, [id, live, every, connected]);

  const retry = useCallback(() => {
    setState((s) => ({ ...s, phase: "loading", reconnecting: false }));
    setAttempt((n) => n + 1);
  }, []);

  // The post-block step: a blocked commenter's lines leave the chat at once
  // and stay out of any read already on its way.
  const [blocked, setBlocked] = useState<ReadonlySet<string>>(new Set());
  useOnBlockChange(({ username, blocked: on }) =>
    setBlocked((prev) => {
      const next = new Set(prev);
      if (on) next.add(username);
      else next.delete(username);
      return next;
    }),
  );
  const shown = useMemo(
    () =>
      blocked.size === 0
        ? state
        : {
            ...state,
            comments: state.comments.filter(
              (c) => !blocked.has(c.author.username),
            ),
          },
    [state, blocked],
  );

  const send = useCallback(
    async (body: string) => {
      const comment = await liveRepo.comment(id, body);
      setState((s) => ({ ...s, comments: [...s.comments, comment] }));
    },
    [id],
  );

  const react = useCallback(
    (kind: "heart" | "applause" | "fire") => {
      void liveRepo.react(id, kind).catch(() => undefined);
    },
    [id],
  );

  const setFollow = useCallback(async (username: string, on: boolean) => {
    setState((s) =>
      s.stream ? { ...s, stream: { ...s.stream, followed: on } } : s,
    );
    try {
      await (on ? followRepo.follow(username) : followRepo.unfollow(username));
    } catch {
      setState((s) =>
        s.stream ? { ...s, stream: { ...s.stream, followed: !on } } : s,
      );
    }
  }, []);

  /** The host ends their own stream that never went live. */
  const endOwn = useCallback(async () => {
    await liveRepo.end(id);
    retry();
  }, [id, retry]);

  return { state: shown, retry, send, react, setFollow, endOwn };
}

/** LV3: the host's own looks, the pinned look picker's choices. */
export function useOwnLooks(username: string | null) {
  const { state, reload } = useLoad<Post[]>(async () => {
    if (!username) return [];
    return (await profilesRepo.posts(username)).items;
  }, username ?? "");
  return { state, reload };
}

/** The looks of the designers who accepted an event's invite: what a host can put in the running order beside their own. */
export function useLineupLooks(eventId: string | null | undefined) {
  const { state } = useLoad<Post[]>(async () => {
    if (!eventId) return [];
    const event = await eventsRepo.get(eventId);
    const pages = await Promise.all(
      (event.lineup ?? [])
        .slice(0, 10)
        .map((d) => profilesRepo.posts(d.username).then((p) => p.items)),
    );
    return pages.flat();
  }, eventId ?? "");
  return state.status === "ready" ? state.data : [];
}

export interface GoLiveInput {
  title: string;
  /** The event a ticketed show sells through; ticketed needs one. */
  eventId?: string | null;
  ticketed?: boolean;
  lookPostId: string | null;
  /** The running order, first to last; empty lists none. */
  lookPostIds?: string[];
  allowComments: boolean;
  /** The host's camera and microphone, sent to the provider's WebRTC ingest. */
  media?: MediaStream | null;
}

export type GoLiveFailure =
  "already_active" | "denied" | "no_tiers" | "no_signal" | "failed";

// The provider answers on the results lane, which the API reads on each of these polls.
const SIGNAL_TRIES = 120;
const SIGNAL_WAIT_MS = 1000;

/** Starts the stream once the provider reports the encoder; waits for it to connect. */
async function startWhenSignalled(id: string) {
  for (let attempt = 1; ; attempt++) {
    try {
      return await liveRepo.start(id);
    } catch (error) {
      const waiting =
        error instanceof ApiError &&
        error.status === 409 &&
        error.code === "stream_not_ready";
      if (!waiting) throw error;
      if (attempt >= SIGNAL_TRIES) throw new NoSignal();
      await new Promise((r) => setTimeout(r, SIGNAL_WAIT_MS));
    }
  }
}

class NoSignal extends Error {}

/** The encoder address; the API answers 202 with no body while the channel is still opening. */
async function ingestWhenOpen(id: string) {
  for (let attempt = 1; attempt <= SIGNAL_TRIES; attempt++) {
    const ingest = await liveRepo.ingest(id);
    if (ingest) return ingest;
    await new Promise((r) => setTimeout(r, SIGNAL_WAIT_MS));
  }
  throw new NoSignal();
}

/** LV3: opens the stream, asks for the encoder address, then starts it. */
export function useGoLive() {
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<GoLiveFailure | null>(null);
  /** The host's stream that is still open, when Go Live was refused for it. */
  const [openId, setOpenId] = useState<string | null>(null);
  const start = useCallback(async (input: GoLiveInput) => {
    setBusy(true);
    setFailure(null);
    setOpenId(null);
    let created: string | null = null;
    try {
      const stream = await liveRepo.create({
        title: input.title.trim(),
        event_id: input.eventId ?? null,
        look_post_id: input.lookPostId,
        allow_comments: input.allowComments,
      });
      created = stream.id;
      if (input.ticketed) {
        try {
          await liveScaleRepo.settings(stream.id, { access: "ticketed" });
        } catch (error) {
          // A stream that can't be ticketed is not left open and free.
          await liveRepo.end(stream.id).catch(() => undefined);
          throw error;
        }
      }
      if (input.lookPostIds?.length) {
        try {
          await liveScaleRepo.setLooks(stream.id, input.lookPostIds);
        } catch (error) {
          // A show whose order was refused is not started with another.
          await liveRepo.end(stream.id).catch(() => undefined);
          throw error;
        }
      }
      const ingest = await ingestWhenOpen(stream.id);
      if (ingest.webrtc_url && input.media) {
        keepPublisher(
          stream.id,
          await whipPublish(ingest.webrtc_url, input.media),
        );
      }
      await startWhenSignalled(stream.id);
      return stream;
    } catch (error) {
      if (created) {
        // A stream that never started is not left open to lock its host out.
        await releasePublisher(created).catch(() => undefined);
        await liveRepo.end(created).catch(() => undefined);
      }
      if (error instanceof ApiError && error.code === "live_already_active") {
        const id = error.details?.stream_id;
        setOpenId(typeof id === "string" ? id : null);
      }
      setFailure(
        error instanceof NoSignal
          ? "no_signal"
          : error instanceof ApiError && error.code === "live_already_active"
            ? "already_active"
            : error instanceof ApiError && error.code === "no_ticket_tiers"
              ? "no_tiers"
              : error instanceof ApiError && error.status === 403
                ? "denied"
                : "failed",
      );
      return null;
    } finally {
      setBusy(false);
    }
  }, []);
  /** Ends the host's other open stream so Go Live can be tried again. */
  const endOpen = useCallback(async () => {
    if (!openId) return;
    await liveRepo.end(openId);
    setOpenId(null);
    setFailure(null);
  }, [openId]);
  return {
    start,
    busy,
    failure,
    openId,
    endOpen,
    clear: () => setFailure(null),
  };
}

export interface BroadcastState {
  phase: "loading" | "live" | "ended" | "unavailable" | "error";
  stream: LiveStream | null;
  comments: LiveComment[];
  reconnecting: boolean;
}

/** LV4: the host's room: count, chat, slow mode and ending the stream. */
export function useBroadcast(id: string) {
  const [state, setState] = useState<BroadcastState>({
    phase: "loading",
    stream: null,
    comments: [],
    reconnecting: false,
  });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let alive = true;
    Promise.all([
      liveRepo.stream(id),
      liveRepo.comments(id).catch(() => ({ items: [] as LiveComment[] })),
    ]).then(
      ([stream, page]) => {
        if (!alive) return;
        setState({
          phase: stream.status === "live" ? "live" : "ended",
          stream,
          comments: page.items,
          reconnecting: false,
        });
      },
      (error: unknown) => {
        if (!alive) return;
        setState((s) => ({
          ...s,
          phase:
            error instanceof ApiError && error.status === 404
              ? "unavailable"
              : error instanceof ApiError && error.status === 410
                ? "ended"
                : "error",
        }));
      },
    );
    return () => {
      alive = false;
    };
  }, [id, attempt]);

  const live = state.phase === "live";
  const connected = useRealtimeConnected();
  const reread = useRef<(() => void) | null>(null);
  useLiveRoom(live ? id : null);
  useRealtimeFrames((frame) => {
    if (
      frame.live_id === id &&
      (frame.t === "live.state" ||
        frame.t === "live.comments" ||
        frame.t === "subscribed")
    ) {
      reread.current?.();
    }
  });
  useEffect(() => {
    if (!live) return;
    let alive = true;
    const tick = () => {
      Promise.all([liveRepo.stream(id), liveRepo.comments(id)]).then(
        ([stream, page]) => {
          if (alive)
            setState((s) => ({
              ...s,
              stream,
              comments: page.items,
              reconnecting: false,
            }));
        },
        () => alive && setState((s) => ({ ...s, reconnecting: true })),
      );
    };
    reread.current = tick;
    const timer = setInterval(
      tick,
      connected ? HOST_SAFETY_POLL_MS : HOST_FALLBACK_POLL_MS,
    );
    return () => {
      alive = false;
      reread.current = null;
      clearInterval(timer);
    };
  }, [id, live, connected]);

  const end = useCallback(async () => {
    await releasePublisher(id).catch(() => undefined);
    await liveRepo.end(id);
    setState((s) => ({ ...s, phase: "ended" }));
  }, [id]);

  const retry = useCallback(() => {
    setState((s) => ({ ...s, phase: "loading" }));
    setAttempt((n) => n + 1);
  }, []);
  return { state, end, retry };
}

/** LV5: how the live went; rereads while the replay is being made. */
export function useLiveSummary(id: string) {
  const { state, update, reload } = useLoad<{
    summary: LiveSummary;
    stream: LiveStream | null;
  }>(async () => {
    const [summary, stream] = await Promise.all([
      liveRepo.summary(id),
      liveRepo.stream(id).catch(() => null),
    ]);
    return { summary, stream };
  }, id);
  const [posting, setPosting] = useState(false);
  const [postFailed, setPostFailed] = useState(false);

  const processing =
    state.status === "ready" &&
    state.data.summary.replay.state === "processing";
  useEffect(() => {
    if (!processing) return;
    const timer = setInterval(() => {
      liveRepo.summary(id).then(
        (summary) => update((data) => ({ ...data, summary })),
        () => undefined,
      );
    }, ROOM_POLL_MS);
    return () => clearInterval(timer);
  }, [id, processing, update]);

  const post = useCallback(async (): Promise<boolean> => {
    setPosting(true);
    setPostFailed(false);
    try {
      await liveRepo.publishReplay(id);
      const summary = await liveRepo.summary(id);
      update((data) => ({ ...data, summary }));
      return true;
    } catch {
      setPostFailed(true);
      return false;
    } finally {
      setPosting(false);
    }
  }, [id, update]);

  const [editing, setEditing] = useState(false);
  /** Hide the published replay from viewers or show it again, or delete it. */
  const change = useCallback(
    async (act: (postId: string) => Promise<unknown>): Promise<boolean> => {
      if (state.status !== "ready" || !state.data.summary.replay.post_id)
        return false;
      setEditing(true);
      try {
        await act(state.data.summary.replay.post_id);
        const summary = await liveRepo.summary(id);
        update((data) => ({ ...data, summary }));
        return true;
      } catch {
        return false;
      } finally {
        setEditing(false);
      }
    },
    [id, state, update],
  );
  const setHidden = useCallback(
    (hidden: boolean) =>
      change((postId) => liveRepo.setReplayHidden(postId, hidden)),
    [change],
  );
  const remove = useCallback(
    () => change((postId) => liveRepo.deleteReplay(postId)),
    [change],
  );

  return {
    state,
    reload,
    post,
    posting,
    postFailed,
    editing,
    setHidden,
    remove,
  };
}
