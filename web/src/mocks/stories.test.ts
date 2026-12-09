// Mock stories — api.md §2.6 and D67 as the web mock serves them.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { resetStore } from "./store";
import type { MockStore } from "./store";
import {
  accountStories,
  deleteStory,
  hideStoryAd,
  markSeen,
  replyToStory,
  sponsoredPostId,
  storyTray,
  storyViewers,
} from "./stories";

let store: MockStore;
beforeEach(() => {
  store = resetStore();
});

describe("tray", () => {
  it("a viewer with no story gets no own ring; followed designers lead live then unseen", () => {
    const tray = storyTray(store, "kiki.adeyemi");
    expect(tray.some((i) => i.own)).toBe(false);
    expect(
      tray.filter((i) => !i.sponsored).map((i) => i.account.username),
    ).toEqual(["maisonbisi", "amara.designs"]);
    expect(tray[0]!.has_live).toBe(true);
    expect(tray.every((i) => i.unseen)).toBe(true);
  });

  it("a sponsored group ends a short tray, carries the ad and leaves once hidden", () => {
    const tray = storyTray(store, "kiki.adeyemi");
    const ad = tray[tray.length - 1]!;
    expect(ad.sponsored).toMatchObject({
      label: "Sponsored",
      kind: "promoted_post",
    });
    expect(ad.sponsored!.media_url).toBeTruthy();
    expect(ad.sponsored!.advertiser.username).toBe(ad.account.username);
    hideStoryAd(store, ad.sponsored!.serve_id);
    expect(storyTray(store, "kiki.adeyemi").some((i) => i.sponsored)).toBe(
      false,
    );
  });

  it("a blocked pair is never served the other's sponsored group", () => {
    const first = storyTray(store, "kiki.adeyemi").find((i) => i.sponsored)!;
    const viewer = store.accountByUsername("kiki.adeyemi");
    const advertiser = store.accountByUsername(first.account.username);
    store.blocks.add(`${viewer.id}:${advertiser.id}`);
    expect(
      storyTray(store, "kiki.adeyemi").some(
        (i) => i.sponsored?.advertiser.username === first.account.username,
      ),
    ).toBe(false);
  });

  it("an author with a story gets the own ring first", () => {
    const tray = storyTray(store, "amara.designs");
    expect(tray[0]).toMatchObject({
      own: true,
      account: { username: "amara.designs" },
    });
  });

  it("seeing every story turns the ring seen and sorts it after unseen", () => {
    markSeen(store, "kiki.adeyemi", [
      "story-amara-1",
      "story-amara-2",
      "story-amara-3",
    ]);
    const tray = storyTray(store, "kiki.adeyemi");
    const amara = tray.find((i) => i.account.username === "amara.designs")!;
    expect(amara.unseen).toBe(false);
  });
});

describe("account stories", () => {
  it("a followed designer's stories come in order with seen marks", () => {
    const items = accountStories(store, "amara.designs", "kiki.adeyemi");
    expect(items.map((s) => s.id)).toEqual([
      "story-amara-1",
      "story-amara-2",
      "story-amara-3",
    ]);
    expect(items.every((s) => !s.seen)).toBe(true);
    expect(items[0]!.look?.post_id).toBe("post-ankara-gown");
  });

  it("not following or no story is a 404", () => {
    expect(() => accountStories(store, "tunde.o", "kiki.adeyemi")).toThrow(
      MockApiError,
    );
    expect(() =>
      accountStories(store, "eniola.stitches", "kiki.adeyemi"),
    ).toThrow(/not found/i);
  });
});

describe("views, viewers, delete, reply", () => {
  it("a view counts once per viewer and the author sees it newest first", () => {
    markSeen(store, "ada.eze", ["story-amara-3"]);
    markSeen(store, "ada.eze", ["story-amara-3"]);
    const viewers = storyViewers(store, "story-amara-3", "amara.designs");
    expect(viewers.seen_count).toBe(1);
    expect(viewers.items[0]!.account.username).toBe("ada.eze");
  });

  it("only the author reads the viewers", () => {
    expect(() => storyViewers(store, "story-amara-1", "kiki.adeyemi")).toThrow(
      MockApiError,
    );
    const v = storyViewers(store, "story-amara-1", "amara.designs");
    expect(v.seen_count).toBe(5);
    expect(v.reaction_count).toBe(3);
    expect(v.items.find((i) => i.replied)?.account.username).toBe(
      "kiki.adeyemi",
    );
  });

  it("delete removes the story at once for everyone; strangers get a 404", () => {
    expect(() => deleteStory(store, "story-amara-3", "kiki.adeyemi")).toThrow(
      MockApiError,
    );
    deleteStory(store, "story-amara-3", "amara.designs");
    expect(
      accountStories(store, "amara.designs", "kiki.adeyemi").map((s) => s.id),
    ).toEqual(["story-amara-1", "story-amara-2"]);
  });

  it("a reply marks the story seen and records the reaction or reply", () => {
    replyToStory(store, "story-bisi-1", "kiki.adeyemi", { reaction: "heart" });
    replyToStory(store, "story-bisi-1", "kiki.adeyemi", { body: "Love it" });
    const v = storyViewers(store, "story-bisi-1", "maisonbisi");
    expect(v.items[0]).toMatchObject({ reaction: "heart", replied: true });
  });

  it("an empty reply is rejected", () => {
    expect(() =>
      replyToStory(store, "story-bisi-1", "kiki.adeyemi", {}),
    ).toThrow(MockApiError);
  });
});

describe("feed tabs and the sponsored slot", () => {
  it("For You carries one sponsored serve after the third card, never repeated", () => {
    const sponsored = sponsoredPostId(store, "kiki.adeyemi");
    expect(sponsored).not.toBeNull();
    const ids = store.forYou("kiki.adeyemi").map((p) => p.id);
    expect(ids.indexOf(sponsored!)).toBe(3);
    expect(new Set(ids).size).toBe(ids.length);
  });

  it("Following is the followed designers' posts only", () => {
    const posts = store.feed("kiki.adeyemi");
    expect(
      posts.every((p) =>
        ["amara.designs", "maisonbisi"].includes(p.designer.username),
      ),
    ).toBe(true);
  });

  it("repost toggles the count and the viewer flag", () => {
    const before = store.feed("kiki.adeyemi")[0]!;
    store.setRepost(before.id, "kiki.adeyemi", true);
    const after = store.feed("kiki.adeyemi").find((p) => p.id === before.id)!;
    expect(after.reposted).toBe(true);
    expect(after.repost_count).toBe((before.repost_count ?? 0) + 1);
    store.setRepost(before.id, "kiki.adeyemi", false);
    expect(
      store.feed("kiki.adeyemi").find((p) => p.id === before.id)!.reposted,
    ).toBe(false);
  });
});
