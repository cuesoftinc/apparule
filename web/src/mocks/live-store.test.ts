// @vitest-environment node
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { LiveStore } from "./live-store";
import { resetStore } from "./store";

const NOW = Date.parse("2026-12-06T10:00:00Z");
let store: LiveStore;

beforeEach(() => {
  store = new LiveStore(() => NOW);
});

const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return `${e.status} ${e.code}`;
    throw e;
  }
  return "ok";
};

describe("live store: streams", () => {
  it("lists live streams with the host's followers first and hides unlisted ones", () => {
    const home = store.home("kiki.adeyemi");
    expect(home.now.map((s) => s.title)).toEqual([
      "Ankara Fittings Live",
      "Aso Oke Runway Show",
    ]);
    expect(home.now.every((s) => s.followed)).toBe(true);
    expect(home.upcoming).toEqual([]);
    expect(home.replays).toEqual([]);
    // The scheduled show is still readable by its id.
    expect(store.stream("kiki.adeyemi", "live-zainab-runway").status).toBe(
      "scheduled",
    );
  });

  it("counts a joiner once per join and refuses a stream that is not live", () => {
    const before = store.stream("kiki.adeyemi", "live-zainab-fittings").viewers;
    store.join("kiki.adeyemi", "live-zainab-fittings");
    expect(store.stream("kiki.adeyemi", "live-zainab-fittings").viewers).toBe(
      before + 1,
    );
    expect(code(() => store.join("kiki.adeyemi", "live-zainab-runway"))).toBe(
      "409 stream_not_ready",
    );
    expect(code(() => store.stream("kiki.adeyemi", "nope"))).toBe(
      "404 not_found",
    );
  });

  it("keeps comments to 200 characters and honours comments off", () => {
    const id = "live-zainab-fittings";
    const sent = store.comment("kiki.adeyemi", id, "  Lovely  ");
    expect(sent.body).toBe("Lovely");
    expect(store.comments(id, 100).items.at(-1)?.id).toBe(sent.id);
    expect(code(() => store.comment("kiki.adeyemi", id, "x".repeat(201)))).toBe(
      "422 validation_failed",
    );
    expect(code(() => store.comment("kiki.adeyemi", id, "   "))).toBe(
      "422 validation_failed",
    );
  });

  it("lets only designers host, one live at a time", () => {
    expect(code(() => store.create("kiki.adeyemi", { title: "Hi" }))).toBe(
      "403 forbidden",
    );
    const s = store.create("amara.designs", { title: "Fittings" });
    expect(s.status).toBe("preparing");
    expect(code(() => store.create("amara.designs", { title: "Again" }))).toBe(
      "409 live_already_active",
    );
    expect(code(() => store.create("amara.designs", { title: "  " }))).toBe(
      "422 validation_failed",
    );
  });

  it("walks a stream through ingest, start, end and summary", () => {
    const s = store.create("amara.designs", { title: "Fittings" });
    expect(code(() => store.start("amara.designs", s.id))).toBe(
      "409 stream_not_ready",
    );
    expect(store.ingest("amara.designs", s.id).stream_key).toBeTruthy();
    expect(store.start("amara.designs", s.id).status).toBe("live");
    expect(code(() => store.ingest("kiki.adeyemi", s.id))).toBe(
      "403 forbidden",
    );
    expect(code(() => store.summary("amara.designs", s.id))).toBe(
      "409 live_not_ended",
    );
    store.end("amara.designs", s.id);
    const done = store.summary("amara.designs", s.id);
    expect(done.status).toBe("ended");
    expect(done.replay.state).toBe("processing");
    expect(code(() => store.stream("kiki.adeyemi", s.id))).toBe("ok");
  });

  it("makes the replay ready after the delay and publishes it on request", () => {
    let now = NOW;
    store = new LiveStore(() => now);
    const s = store.create("amara.designs", { title: "Fittings" });
    store.ingest("amara.designs", s.id);
    store.start("amara.designs", s.id);
    store.end("amara.designs", s.id);
    now += 5_000;
    expect(store.summary("amara.designs", s.id).replay.state).toBe("ready");
    store.publishReplay("amara.designs", s.id);
    now += 5_000;
    const after = store.summary("amara.designs", s.id).replay;
    expect(after.state).toBe("published");
    expect(after.post_id).toBeTruthy();
  });
});

describe("live store: events", () => {
  it("lists published events soonest first and filters by city", () => {
    const all = store.listEvents("kiki.adeyemi", {}, null, 50);
    const starts = all.items.map((e) => e.starts_at);
    expect([...starts].sort()).toEqual(starts);
    expect(all.items[0].title).toBe("Ankara Night Market");
    const lagos = store.listEvents("kiki.adeyemi", { city: "Lagos" }, null, 50);
    expect(lagos.items.every((e) => e.venue?.city === "Lagos")).toBe(true);
    const week = store.listEvents(
      "kiki.adeyemi",
      { week: "africa-fashion-week-nigeria" },
      null,
      50,
    );
    expect(week.items.map((e) => e.title)).toEqual(["Lagos Designers Pop-Up"]);
  });

  it("moves the counts with one answer and clears on a second", () => {
    const before = store.event("kiki.adeyemi", "evt-ankara-night-market");
    const going = store.rsvp("kiki.adeyemi", before.id, "going");
    expect(going.going_count).toBe(before.going_count + 1);
    expect(going.my_rsvp?.state).toBe("going");
    const interested = store.rsvp("kiki.adeyemi", before.id, "interested");
    expect(interested.going_count).toBe(before.going_count);
    expect(interested.interested_count).toBe(before.interested_count + 1);
    const none = store.rsvp("kiki.adeyemi", before.id, null);
    expect(none.interested_count).toBe(before.interested_count);
    expect(none.my_rsvp).toBeUndefined();
  });

  it("refuses an answer on a cancelled event", () => {
    store.patchEvent("kola.studio", "evt-ankara-night-market", {
      status: "cancelled",
    });
    expect(
      code(() =>
        store.rsvp("kiki.adeyemi", "evt-ankara-night-market", "going"),
      ),
    ).toBe("403 forbidden".replace("403 forbidden", "409 event_cancelled"));
  });

  it("creates events only for designers and only in the future", () => {
    const body = {
      kind: "runway_show" as const,
      title: "Studio Night",
      starts_at: new Date(NOW + 86_400_000).toISOString(),
      ends_at: new Date(NOW + 90_000_000).toISOString(),
      timezone: "Africa/Lagos",
      online: true,
    };
    expect(code(() => store.createEvent("kiki.adeyemi", body))).toBe(
      "403 forbidden",
    );
    expect(
      code(() =>
        store.createEvent("amara.designs", {
          ...body,
          starts_at: new Date(NOW - 1000).toISOString(),
        }),
      ),
    ).toBe("422 event_in_past");
    expect(
      code(() => store.createEvent("amara.designs", { ...body, title: " " })),
    ).toBe("422 validation_failed");
    const made = store.createEvent("amara.designs", body);
    expect(made.is_host).toBe(true);
    expect(store.event("amara.designs", made.id).title).toBe("Studio Night");
  });

  it("shows the guest list to the host only", () => {
    const going = store.attendees(
      "kola.studio",
      "evt-ankara-night-market",
      "going",
    );
    const interested = store.attendees(
      "kola.studio",
      "evt-ankara-night-market",
      "interested",
    );
    expect(going.items.length).toBeGreaterThan(0);
    expect(interested.items.every((a) => a.state === "interested")).toBe(true);
    expect(
      code(() =>
        store.attendees("kiki.adeyemi", "evt-ankara-night-market", "going"),
      ),
    ).toBe("404 not_found");
  });
});

describe("live store: fashion weeks", () => {
  it("serves the hub and one week with its runways and events", () => {
    expect(store.fashionWeeks().map((w) => w.name)).toEqual([
      "Africa Fashion Week Nigeria",
      "Edo Carnival",
      "Accra Fashion Week",
    ]);
    const one = store.fashionWeek(
      "kiki.adeyemi",
      "africa-fashion-week-nigeria",
    );
    expect(one.runways).toHaveLength(2);
    expect(one.events).toHaveLength(1);
    expect(code(() => store.fashionWeek("kiki.adeyemi", "nope"))).toBe(
      "404 not_found",
    );
  });

  it("each week card's counts are what its page shows", () => {
    for (const week of store.fashionWeeks()) {
      const page = store.fashionWeek("kiki.adeyemi", week.slug);
      expect([week.slug, week.runway_count, week.event_count]).toEqual([
        week.slug,
        page.runways?.length,
        page.events?.length,
      ]);
    }
  });
});

describe("live store: a blocked pair", () => {
  it("leaves the board, the events and the pages; an unblock brings them back", () => {
    const main = resetStore();
    const viewer = "kiki.adeyemi";
    const stream = store.home(viewer).now[0]!;
    const host = stream.host;
    const hostEvents = () =>
      store
        .listEvents(viewer, {}, null, 100)
        .items.filter((e) => e.host.username === host.username);
    const event = hostEvents()[0];
    // Read first, so the absence later is the block.
    expect(store.home(viewer).now.map((s) => s.id)).toContain(stream.id);
    main.setBlock(viewer, host.username, true, null, {
      id: host.id,
      username: host.username,
      display_name: host.display_name,
      avatar_url: host.avatar_url,
    });
    expect(store.home(viewer).now.map((s) => s.id)).not.toContain(stream.id);
    expect(hostEvents()).toEqual([]);
    expect(code(() => store.stream(viewer, stream.id))).toBe("404 not_found");
    if (event) {
      expect(code(() => store.event(viewer, event.id))).toBe("404 not_found");
    }
    main.setBlock(viewer, host.username, false);
    expect(store.home(viewer).now.map((s) => s.id)).toContain(stream.id);
  });
});
