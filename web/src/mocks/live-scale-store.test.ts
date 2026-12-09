import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { resetLiveStore } from "./live-store";
import {
  LOAD_STEPS,
  LiveScaleStore,
  loadOf,
  resetLiveScale,
} from "./live-scale-store";

const FREE = "live-zainab-fittings";
const TICKETED = "live-ade-aso-oke";
const HOST = "atelier.zainab";
const VIEWER = "kiki.adeyemi";

let scale: LiveScaleStore;
beforeEach(() => {
  resetLiveStore();
  scale = resetLiveScale();
});

function refused(fn: () => unknown) {
  try {
    fn();
  } catch (e) {
    return e as MockApiError;
  }
  throw new Error("expected a refusal");
}

describe("loadOf", () => {
  it("steps the room down as the audience grows", () => {
    expect(loadOf(LOAD_STEPS.busy - 1, 3)).toMatchObject({
      level: "normal",
      chat: "open",
      slow_mode_s: 3,
    });
    expect(loadOf(LOAD_STEPS.busy, 3)).toMatchObject({
      level: "busy",
      chat: "open",
      slow_mode_s: 8,
    });
    expect(loadOf(LOAD_STEPS.heavy, 3)).toMatchObject({
      level: "heavy",
      chat: "followers",
      slow_mode_s: 20,
    });
    expect(loadOf(LOAD_STEPS.overflow, 3)).toMatchObject({
      level: "overflow",
      chat: "closed",
      slow_mode_s: 30,
      poll_comments_ms: 15000,
    });
  });
  it("keeps a host's slower slow mode", () => {
    expect(loadOf(LOAD_STEPS.busy, 25).slow_mode_s).toBe(25);
  });
});

describe("running order", () => {
  it("seeds a live stream with looks and one on the runway", () => {
    const looks = scale.looks(VIEWER, FREE);
    expect(looks).toHaveLength(4);
    expect(looks.filter((l) => l.current)).toHaveLength(1);
    expect(looks[3].orderable).toBe(false);
  });
  it("moves the runway to the look the host shows, and only for the host", () => {
    expect(
      refused(() => scale.showLook(VIEWER, FREE, `${FREE}-look-3`)).status,
    ).toBe(404);
    scale.showLook(HOST, FREE, `${FREE}-look-3`);
    const looks = scale.looks(VIEWER, FREE);
    expect(looks.find((l) => l.current)?.id).toBe(`${FREE}-look-3`);
    expect(looks.filter((l) => l.current)).toHaveLength(1);
    expect(refused(() => scale.showLook(HOST, FREE, "nope")).status).toBe(404);
  });
});

describe("ticketed access", () => {
  it("admits the host and ticket holders, and refuses everyone else with the event", () => {
    const err = refused(() => scale.looks(VIEWER, TICKETED));
    expect(err.status).toBe(403);
    expect(err.details).toMatchObject({ reason: "ticket_required" });
    expect(err.details?.event_id).toBeTruthy();
    scale.grantTicket(VIEWER, TICKETED);
    expect(scale.looks(VIEWER, TICKETED)).toHaveLength(4);
    expect(scale.looks("house.ade", TICKETED)).toHaveLength(4);
  });
  it("opens a free stream to anyone", () => {
    expect(() => scale.looks("someone.else", FREE)).not.toThrow();
  });
  it("won't change access under a live show", () => {
    expect(refused(() => scale.setAccess(HOST, FREE, "ticketed")).status).toBe(
      409,
    );
    expect(refused(() => scale.setAccess(VIEWER, FREE, "free")).status).toBe(
      404,
    );
  });
});

describe("highlights", () => {
  it("cuts a clip, settles it, posts it as a reel once", () => {
    expect(refused(() => scale.clip(VIEWER, FREE, 0, 30)).status).toBe(404);
    expect(refused(() => scale.clip(HOST, FREE, 10, 11)).status).toBe(422);
    expect(refused(() => scale.clip(HOST, FREE, 0, 91)).status).toBe(422);
    const made = scale.clip(HOST, FREE, 60, 90, "The cape");
    expect(made).toMatchObject({
      status: "requested",
      source: "host",
      caption: "The cape",
    });
    expect(refused(() => scale.postHighlight(HOST, FREE, made.id)).status).toBe(
      409,
    );
    scale.settle(FREE);
    expect(scale.highlights(HOST, FREE)[0].status).toBe("ready");
    const posted = scale.postHighlight(HOST, FREE, made.id);
    expect(posted.status).toBe("posted");
    expect(scale.postHighlight(HOST, FREE, made.id).post_id).toBe(
      posted.post_id,
    );
    scale.discard(HOST, FREE, made.id);
    expect(scale.highlights(HOST, FREE)).toHaveLength(0);
  });
  it("keeps clips to their host", () => {
    expect(refused(() => scale.highlights(VIEWER, FREE)).status).toBe(404);
  });
});
