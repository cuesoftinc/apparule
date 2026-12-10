// The socket client: connect with a ticket, deliver frames, join rooms again
// after a reconnect, back off, and report whether it is up.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import {
  RealtimeClient,
  type RealtimeFrame,
  type SocketLike,
} from "./realtime";

class FakeSocket implements SocketLike {
  readyState = 0;
  onopen: (() => void) | null = null;
  onclose: (() => void) | null = null;
  onerror: (() => void) | null = null;
  onmessage: ((e: { data: unknown }) => void) | null = null;
  sent: string[] = [];
  constructor(readonly url: string) {}
  send(data: string) {
    this.sent.push(data);
  }
  close() {
    this.readyState = 3;
    this.onclose?.();
  }
  open() {
    this.readyState = 1;
    this.onopen?.();
  }
  say(frame: object) {
    this.onmessage?.({ data: JSON.stringify(frame) });
  }
}

let sockets: FakeSocket[];
let ticket: ReturnType<typeof vi.fn>;

const make = (enabled = true) =>
  new RealtimeClient({
    enabled,
    ticket: ticket as never,
    open: (url) => {
      const s = new FakeSocket(url);
      sockets.push(s);
      return s;
    },
    random: () => 0,
  });

const flush = () => vi.advanceTimersByTimeAsync(0);

beforeEach(() => {
  vi.useFakeTimers();
  sockets = [];
  ticket = vi.fn().mockResolvedValue({
    url: "wss://rt.test/v1/socket",
    ticket: "ws1.a.b",
    expires_at: "",
  });
});
afterEach(() => vi.useRealTimers());

describe("RealtimeClient", () => {
  it("opens with the ticket once someone listens and reports connected", async () => {
    const c = make();
    const changes = vi.fn();
    c.onStatus(changes);
    c.subscribe(() => undefined);
    await flush();
    expect(sockets).toHaveLength(1);
    expect(sockets[0].url).toBe("wss://rt.test/v1/socket?ticket=ws1.a.b");
    expect(c.connected()).toBe(false);
    sockets[0].open();
    expect(c.connected()).toBe(true);
    expect(changes).toHaveBeenCalledTimes(1);
  });

  it("does nothing when disabled", async () => {
    const c = make(false);
    c.subscribe(() => undefined);
    await flush();
    expect(ticket).not.toHaveBeenCalled();
    expect(c.connected()).toBe(false);
  });

  it("delivers frames and ignores junk", async () => {
    const c = make();
    const got: RealtimeFrame[] = [];
    c.subscribe((f) => got.push(f));
    await flush();
    sockets[0].open();
    sockets[0].say({ t: "inbox.updated", conversation_id: "c" });
    sockets[0].onmessage?.({ data: "not json" });
    sockets[0].onmessage?.({ data: JSON.stringify({ x: 1 }) });
    expect(got).toEqual([{ t: "inbox.updated", conversation_id: "c" }]);
  });

  it("sends frames only while open", async () => {
    const c = make();
    c.subscribe(() => undefined);
    expect(c.send({ t: "typing" })).toBe(false);
    await flush();
    sockets[0].open();
    expect(c.send({ t: "typing", conversation_id: "c" })).toBe(true);
    expect(sockets[0].sent).toEqual([
      JSON.stringify({ t: "typing", conversation_id: "c" }),
    ]);
  });

  it("reconnects with a new ticket after a goodbye and joins its rooms again", async () => {
    const c = make();
    c.subscribe(() => undefined);
    const leave = c.joinRoom("live-1");
    await flush();
    sockets[0].open();
    expect(sockets[0].sent).toContain(
      JSON.stringify({ t: "subscribe", live_id: "live-1" }),
    );
    sockets[0].say({ t: "goodbye", reason: "ticket_expired" });
    expect(c.connected()).toBe(false);
    await vi.advanceTimersByTimeAsync(1_000);
    expect(sockets).toHaveLength(2);
    expect(ticket).toHaveBeenCalledTimes(2);
    sockets[1].open();
    expect(sockets[1].sent).toContain(
      JSON.stringify({ t: "subscribe", live_id: "live-1" }),
    );
    leave();
    expect(sockets[1].sent.at(-1)).toBe(
      JSON.stringify({ t: "unsubscribe", live_id: "live-1" }),
    );
  });

  it("shares a room between two screens", async () => {
    const c = make();
    c.subscribe(() => undefined);
    await flush();
    sockets[0].open();
    const a = c.joinRoom("r");
    const b = c.joinRoom("r");
    a();
    expect(
      sockets[0].sent.filter((s) => s.includes("unsubscribe")),
    ).toHaveLength(0);
    b();
    expect(
      sockets[0].sent.filter((s) => s.includes("unsubscribe")),
    ).toHaveLength(1);
  });

  it("backs off after a failed connection and resets once open", async () => {
    const c = make();
    c.subscribe(() => undefined);
    await flush();
    sockets[0].close();
    await vi.advanceTimersByTimeAsync(499);
    expect(sockets).toHaveLength(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(sockets).toHaveLength(2);
    sockets[1].close();
    await vi.advanceTimersByTimeAsync(999);
    expect(sockets).toHaveLength(2);
    await vi.advanceTimersByTimeAsync(1);
    expect(sockets).toHaveLength(3);
    sockets[2].open();
    sockets[2].close();
    await vi.advanceTimersByTimeAsync(500);
    expect(sockets).toHaveLength(4);
  });

  it("waits five minutes when there is no gateway", async () => {
    ticket.mockRejectedValue(new ApiError("realtime_unavailable", "no", 503));
    const c = make();
    c.subscribe(() => undefined);
    await flush();
    await vi.advanceTimersByTimeAsync(4 * 60_000);
    expect(ticket).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(60_000);
    expect(ticket).toHaveBeenCalledTimes(2);
    expect(sockets).toHaveLength(0);
  });

  it("closes after the last listener leaves, not at once", async () => {
    const c = make();
    const stop = c.subscribe(() => undefined);
    await flush();
    sockets[0].open();
    stop();
    expect(c.connected()).toBe(true);
    await vi.advanceTimersByTimeAsync(5_000);
    expect(c.connected()).toBe(false);
    expect(sockets[0].readyState).toBe(3);
  });
});
