// Socket transport for api/realtime (api.md §2.5). Frames are pointers: the
// screens that listen fetch the body over REST. While the socket is down
// `connected()` is false and every screen falls back to its own polling.
import { ApiError } from "@/lib/api";
import { env } from "@/config/env";
import {
  realtimeRepo,
  type SocketTicket,
} from "@/models/repositories/realtime-repo";

export interface RealtimeFrame {
  t: string;
  conversation_id?: string;
  message_id?: string;
  account_id?: string;
  live_id?: string;
  status?: string;
  viewers?: number;
  count?: number;
  look_id?: string;
  reason?: string;
}

export interface SocketLike {
  readyState: number;
  onopen: (() => void) | null;
  onclose: (() => void) | null;
  onerror: (() => void) | null;
  onmessage: ((e: { data: unknown }) => void) | null;
  send(data: string): void;
  close(): void;
}

export interface RealtimeDeps {
  enabled: boolean;
  ticket: () => Promise<SocketTicket>;
  open: (url: string) => SocketLike;
  /** Random 0..1, for jitter. */
  random?: () => number;
}

const OPEN = 1;
const MIN_DELAY_MS = 1_000;
const MAX_DELAY_MS = 60_000;
/** No gateway, or too many tickets: ask again only after this. */
const UNAVAILABLE_DELAY_MS = 5 * 60_000;
/** The last listener leaving closes the socket after this, so a page change keeps it. */
const IDLE_CLOSE_MS = 5_000;

type Listener = (frame: RealtimeFrame) => void;

export class RealtimeClient {
  private listeners = new Set<Listener>();
  private statusListeners = new Set<() => void>();
  private rooms = new Map<string, number>();
  private socket: SocketLike | null = null;
  private isConnected = false;
  private attempt = 0;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private idleTimer: ReturnType<typeof setTimeout> | null = null;
  private connecting = false;
  private stopped = true;

  constructor(private readonly deps: RealtimeDeps) {}

  connected(): boolean {
    return this.isConnected;
  }

  /** Listens to every frame; the first listener starts the socket. */
  subscribe(listener: Listener): () => void {
    this.listeners.add(listener);
    if (this.idleTimer) clearTimeout(this.idleTimer);
    this.idleTimer = null;
    this.start();
    return () => {
      this.listeners.delete(listener);
      this.stopIfIdle();
    };
  }

  /** Called when `connected()` changes. */
  onStatus(listener: () => void): () => void {
    this.statusListeners.add(listener);
    return () => this.statusListeners.delete(listener);
  }

  /** Joins a live room (counted: two screens on one room share it). */
  joinRoom(liveId: string): () => void {
    this.rooms.set(liveId, (this.rooms.get(liveId) ?? 0) + 1);
    if ((this.rooms.get(liveId) ?? 0) === 1) {
      this.send({ t: "subscribe", live_id: liveId });
    }
    return () => {
      const n = (this.rooms.get(liveId) ?? 1) - 1;
      if (n <= 0) {
        this.rooms.delete(liveId);
        this.send({ t: "unsubscribe", live_id: liveId });
      } else {
        this.rooms.set(liveId, n);
      }
    };
  }

  /** Sends a client frame; false when the socket is not open. */
  send(frame: Record<string, unknown>): boolean {
    if (!this.socket || this.socket.readyState !== OPEN) return false;
    this.socket.send(JSON.stringify(frame));
    return true;
  }

  private start() {
    if (!this.deps.enabled || !this.stopped) return;
    this.stopped = false;
    this.attempt = 0;
    void this.connect();
  }

  private stopIfIdle() {
    if (this.listeners.size > 0 || this.idleTimer) return;
    this.idleTimer = setTimeout(() => {
      this.idleTimer = null;
      if (this.listeners.size > 0) return;
      this.stopped = true;
      if (this.timer) clearTimeout(this.timer);
      this.timer = null;
      this.socket?.close();
      this.socket = null;
      this.setConnected(false);
    }, IDLE_CLOSE_MS);
  }

  private setConnected(value: boolean) {
    if (this.isConnected === value) return;
    this.isConnected = value;
    for (const l of [...this.statusListeners]) l();
  }

  private schedule(delay: number) {
    if (this.stopped) return;
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.timer = null;
      void this.connect();
    }, delay);
  }

  private backoff(): number {
    const base = Math.min(MAX_DELAY_MS, MIN_DELAY_MS * 2 ** this.attempt);
    this.attempt += 1;
    return base / 2 + (this.deps.random ?? Math.random)() * (base / 2);
  }

  private async connect() {
    if (this.stopped || this.connecting || this.socket) return;
    this.connecting = true;
    let ticket: SocketTicket;
    try {
      ticket = await this.deps.ticket();
    } catch (error) {
      this.connecting = false;
      const status = error instanceof ApiError ? error.status : 0;
      this.schedule(
        status === 503 || status === 429 || status === 404 || status === 401
          ? UNAVAILABLE_DELAY_MS
          : this.backoff(),
      );
      return;
    }
    this.connecting = false;
    if (this.stopped) return;
    let socket: SocketLike;
    try {
      socket = this.deps.open(
        `${ticket.url}?ticket=${encodeURIComponent(ticket.ticket)}`,
      );
    } catch {
      this.schedule(this.backoff());
      return;
    }
    this.socket = socket;
    socket.onopen = () => {
      if (this.socket !== socket) return;
      this.attempt = 0;
      for (const liveId of this.rooms.keys()) {
        this.send({ t: "subscribe", live_id: liveId });
      }
      this.setConnected(true);
    };
    socket.onmessage = (event) => {
      if (this.socket !== socket) return;
      const frame = parse(event.data);
      if (!frame) return;
      if (frame.t === "goodbye") {
        // The gateway is done with this socket: reconnect with a new ticket.
        socket.close();
        return;
      }
      for (const l of [...this.listeners]) l(frame);
    };
    const closed = () => {
      if (this.socket !== socket) return;
      this.socket = null;
      this.setConnected(false);
      this.schedule(this.backoff());
    };
    socket.onclose = closed;
    socket.onerror = () => undefined;
  }
}

const parse = (data: unknown): RealtimeFrame | null => {
  if (typeof data !== "string") return null;
  try {
    const frame = JSON.parse(data) as RealtimeFrame;
    return frame && typeof frame.t === "string" ? frame : null;
  } catch {
    return null;
  }
};

export const realtime = new RealtimeClient({
  enabled: env.realtime && typeof WebSocket !== "undefined",
  ticket: () => realtimeRepo.ticket(),
  open: (url) => new WebSocket(url) as unknown as SocketLike,
});
