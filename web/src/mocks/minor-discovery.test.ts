// D72 discovery in the mock, as the engine answers: an account that answered
// 18 or older does not come across a 13 to 17 account it has no tie to.
import { beforeEach, describe, expect, it } from "vitest";
import { LiveStore } from "./live-store";
import { resetStore } from "./store";
import { sponsoredPostId } from "./stories";
import type { MockStore } from "./store";

let store: MockStore;

beforeEach(() => {
  store = resetStore();
});

const viewerName = "kiki.adeyemi";

/** A designer with a look whom the viewer neither follows nor shares an order with. */
function stranger(): { teen: string; look: string; other: string } {
  const viewer = store.accountByUsername(viewerName);
  // The sponsored slot is an adult's campaign (a 13 to 17 account runs none).
  const sponsored = store.posts.find(
    (p) => p.id === sponsoredPostId(store, viewerName),
  )?.designer.username;
  const teen = store.designers.find(
    (d) =>
      d.username !== viewerName &&
      d.username !== sponsored &&
      store.posts.some((p) => p.designer.username === d.username),
  )!;
  const other = store.designers.find(
    (d) => d.username !== viewerName && d.username !== teen.username,
  )!;
  expect(teen && other).toBeTruthy();
  store.follows.delete(`${viewer.id}:${teen.username}`);
  store.orders = store.orders.filter(
    (o) =>
      !(o.customer.id === viewer.id && o.designer.username === teen.username) &&
      !(
        o.designer.username === viewerName &&
        o.customer.username === teen.username
      ),
  );
  const look = store.posts.find((p) => p.designer.username === teen.username)!;
  return { teen: teen.username, look: look.id, other: other.username };
}

function band(username: string, value: "13_17" | "18_plus" | null) {
  store.accountByUsername(username).age_band = value;
}

describe("an adult does not discover a 13 to 17 account (D72)", () => {
  it("leaves the teen out of every discovery read until there is a tie", () => {
    const { teen, look, other } = stranger();
    store.setFollow(teen, other, true);
    store.setRepost(look, other, true);
    band(viewerName, "18_plus");
    band(teen, "13_17");
    const teenDisplay = store.designerByUsername(teen)!.display_name;

    const seen = () => ({
      search: store
        .searchDesigners(teenDisplay, viewerName)
        .some((u) => u.username === teen),
      suggested: store
        .suggestedDesigners(viewerName)
        .some((u) => u.username === teen),
      explore: store.explore(viewerName).some((p) => p.id === look),
      forYou: store.forYou(viewerName).some((p) => p.id === look),
      followers: store
        .followersOf(other, viewerName)
        .some((u) => u.username === teen),
      reposts: store
        .repostedPostsBy(other, viewerName)
        .some((p) => p.id === look),
      reels: store.discoverableBy(viewerName, teen),
    });
    const none = {
      search: false,
      suggested: false,
      explore: false,
      forYou: false,
      followers: false,
      reposts: false,
      reels: false,
    };
    expect(seen()).toEqual(none);

    // The owner of a list keeps it whole.
    expect(
      store.followersOf(other, other).some((u) => u.username === teen),
    ).toBe(true);

    // A viewer who has not answered is held to the adult's rule.
    band(viewerName, null);
    expect(seen()).toEqual(none);

    // A viewer who answered 13 to 17 sees what it saw before.
    band(viewerName, "13_17");
    expect(seen()).toEqual({
      ...none,
      search: true,
      explore: true,
      forYou: true,
      followers: true,
      reposts: true,
      reels: true,
    });

    // An adult who follows the teen finds them again, but never in suggestions.
    band(viewerName, "18_plus");
    store.setFollow(viewerName, teen, true);
    expect(seen()).toEqual({
      search: true,
      suggested: false,
      explore: true,
      forYou: true,
      followers: true,
      reposts: true,
      reels: true,
    });
  });

  it("holds an account with no band to the same rule", () => {
    const { teen, look } = stranger();
    band(viewerName, "18_plus");
    band(teen, null);
    expect(store.explore(viewerName).some((p) => p.id === look)).toBe(false);
    expect(store.discoverableBy(viewerName, teen)).toBe(false);
    band(viewerName, null);
    expect(store.explore(viewerName).some((p) => p.id === look)).toBe(false);
    expect(store.discoverableBy(viewerName, teen)).toBe(false);
    expect(store.discoverableBy("nobody.signed.in", teen)).toBe(false);
    band(viewerName, "13_17");
    expect(store.explore(viewerName).some((p) => p.id === look)).toBe(true);
  });

  it("leaves a 13 to 17 host's events out of event lists and fashion weeks", () => {
    const now = Date.parse("2026-12-06T10:00:00Z");
    const live = new LiveStore(() => now);
    const host = "amara.designs";
    const week = "africa-fashion-week-nigeria";
    const viewer = store.accountByUsername(viewerName);
    store.follows.delete(`${viewer.id}:${host}`);
    store.orders = store.orders.filter(
      (o) =>
        !(o.customer.id === viewer.id && o.designer.username === host) &&
        !(o.designer.username === viewerName && o.customer.username === host),
    );
    band(viewerName, "18_plus");
    const made = live.createEvent(host, {
      kind: "runway_show",
      title: "Studio Night",
      starts_at: new Date(now + 86_400_000).toISOString(),
      ends_at: new Date(now + 90_000_000).toISOString(),
      timezone: "Africa/Lagos",
      online: true,
      fashion_week: week,
    });
    live.patchEvent(host, made.id, { status: "published" });
    band(host, "13_17");
    const seen = (who: string) => ({
      list: live
        .listEvents(who, {}, null, 100)
        .items.some((e) => e.id === made.id),
      week: (live.fashionWeek(who, week).events ?? []).some(
        (e) => e.id === made.id,
      ),
    });

    expect(seen(viewerName)).toEqual({ list: false, week: false });
    band(viewerName, null);
    expect(seen(viewerName)).toEqual({ list: false, week: false });
    band(viewerName, "13_17");
    expect(seen(viewerName)).toEqual({ list: true, week: true });
    expect(seen(host)).toEqual({ list: true, week: true });
    band(viewerName, "18_plus");
    store.setFollow(viewerName, host, true);
    expect(seen(viewerName)).toEqual({ list: true, week: true });
  });
});
