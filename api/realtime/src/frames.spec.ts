import { randomUUID } from "node:crypto";
import { inbound, outbound } from "./frames";

const c = randomUUID();
const m = randomUUID();
const live = randomUUID();

describe("outbound frames", () => {
  it("copies only the pointer fields of an inbox ping", () => {
    const raw = JSON.stringify({
      t: "inbox.updated",
      conversation_id: c,
      message_id: m,
      body: "secret",
    });
    expect(outbound("account", "a", raw)).toEqual({
      t: "inbox.updated",
      conversation_id: c,
      message_id: m,
    });
  });

  it("drops frames of another kind, bad ids and junk", () => {
    expect(
      outbound(
        "account",
        "a",
        JSON.stringify({
          t: "live.state",
          live_id: live,
          status: "live",
          viewers: 1,
        }),
      ),
    ).toBeUndefined();
    expect(
      outbound(
        "account",
        "a",
        JSON.stringify({
          t: "inbox.updated",
          conversation_id: "x",
          message_id: m,
        }),
      ),
    ).toBeUndefined();
    expect(outbound("account", "a", "not json")).toBeUndefined();
    expect(outbound("account", "a", "7")).toBeUndefined();
  });

  it("passes live frames only for the room's own id", () => {
    const state = JSON.stringify({
      t: "live.state",
      live_id: live,
      status: "live",
      viewers: 3,
      extra: 1,
    });
    expect(outbound("live", live, state)).toEqual({
      t: "live.state",
      live_id: live,
      status: "live",
      viewers: 3,
    });
    expect(outbound("live", randomUUID(), state)).toBeUndefined();
    expect(
      outbound(
        "live",
        live,
        JSON.stringify({ t: "live.comments", live_id: live }),
      ),
    ).toEqual({ t: "live.comments", live_id: live });
    expect(
      outbound(
        "live",
        live,
        JSON.stringify({ t: "live.hearts", live_id: live, count: 0 }),
      ),
    ).toBeUndefined();
  });

  it("allows only the three goodbye reasons", () => {
    expect(
      outbound(
        "account",
        "a",
        JSON.stringify({ t: "goodbye", reason: "blocked" }),
      ),
    ).toEqual({ t: "goodbye", reason: "blocked" });
    expect(
      outbound("account", "a", JSON.stringify({ t: "goodbye", reason: "x" })),
    ).toBeUndefined();
  });
});

describe("inbound frames", () => {
  it("accepts the four client frames and clamps hearts", () => {
    expect(
      inbound(JSON.stringify({ t: "typing", conversation_id: c })),
    ).toEqual({ t: "typing", conversation_id: c });
    expect(inbound(JSON.stringify({ t: "subscribe", live_id: live }))).toEqual({
      t: "subscribe",
      live_id: live,
    });
    expect(
      inbound(JSON.stringify({ t: "hearts", live_id: live, count: 500 })),
    ).toEqual({ t: "hearts", live_id: live, count: 20 });
    expect(inbound(JSON.stringify({ t: "hearts", live_id: live }))).toEqual({
      t: "hearts",
      live_id: live,
      count: 1,
    });
  });

  it("refuses unknown types and bad ids", () => {
    expect(inbound(JSON.stringify({ t: "inbox.updated" }))).toBeUndefined();
    expect(
      inbound(JSON.stringify({ t: "typing", conversation_id: "../x" })),
    ).toBeUndefined();
    expect(inbound("[]")).toBeUndefined();
  });
});
