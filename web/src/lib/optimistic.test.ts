// The optimistic helper: immediate local state, rollback, coalesced taps,
// stale answers and one shared copy per item.
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  engagementStore,
  followStore,
  seedEngagement,
  setEngagement,
  setFollow,
  withEngagement,
} from "./optimistic";

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

const post = { id: "p1", liked: false, like_count: 3 };

beforeEach(() => {
  engagementStore.reset();
  followStore.reset();
});

describe("setEngagement", () => {
  it("shows the change before the request answers", async () => {
    const answer = deferred<void>();
    const send = vi.fn(() => answer.promise);
    const done = setEngagement("like", post, true, send);
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
    expect(send).toHaveBeenCalledWith(true);
    answer.resolve();
    await done;
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
  });

  it("rolls back to the last confirmed state when the send fails", async () => {
    const answer = deferred<void>();
    const done = setEngagement(
      "like",
      post,
      true,
      () => answer.promise,
      () => new Error("like_failed"),
    );
    answer.reject(new Error("network"));
    await expect(done).rejects.toThrow("like_failed");
    expect(engagementStore.get("p1")).toMatchObject({
      liked: false,
      like_count: 3,
    });
  });

  it("sends only the final wanted state after like, unlike, like", async () => {
    const first = deferred<void>();
    const send = vi.fn(() => first.promise);
    const a = setEngagement("like", post, true, send);
    const b = setEngagement("like", post, false, send);
    const c = setEngagement("like", post, true, send);
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
    first.resolve();
    await Promise.all([a, b, c]);
    expect(send).toHaveBeenCalledTimes(1);
    expect(send).toHaveBeenLastCalledWith(true);
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
  });

  it("follows a send in flight with the newer wanted state", async () => {
    const first = deferred<void>();
    const second = deferred<void>();
    const send = vi
      .fn<(on: boolean) => Promise<void>>()
      .mockReturnValueOnce(first.promise)
      .mockReturnValueOnce(second.promise);
    const a = setEngagement("like", post, true, send);
    const b = setEngagement("like", post, false, send);
    first.resolve();
    await vi.waitFor(() => expect(send).toHaveBeenCalledTimes(2));
    expect(send).toHaveBeenLastCalledWith(false);
    second.resolve();
    await Promise.all([a, b]);
    expect(engagementStore.get("p1")).toMatchObject({
      liked: false,
      like_count: 3,
    });
  });

  it("never lets a stale answer overwrite a newer tap", async () => {
    const item = { id: "p2", reposted: false, repost_count: 5 };
    const first = deferred<number>();
    const second = deferred<number>();
    const send = vi
      .fn<(on: boolean) => Promise<number>>()
      .mockReturnValueOnce(first.promise)
      .mockReturnValueOnce(second.promise);
    const a = setEngagement("repost", item, true, send);
    const b = setEngagement("repost", item, false, send);
    first.resolve(99);
    await vi.waitFor(() => expect(send).toHaveBeenCalledTimes(2));
    expect(engagementStore.get("p2")).toMatchObject({
      reposted: false,
      repost_count: 5,
    });
    second.resolve(5);
    await Promise.all([a, b]);
    expect(engagementStore.get("p2")).toMatchObject({
      reposted: false,
      repost_count: 5,
    });
  });

  it("takes the server count when the latest send answers one", async () => {
    const item = { id: "p3", reposted: false, repost_count: 5 };
    await setEngagement("repost", item, true, async () => 8);
    expect(engagementStore.get("p3")).toMatchObject({
      reposted: true,
      repost_count: 8,
    });
  });

  it("rolls back to the earlier confirmed state when a later send fails", async () => {
    const first = deferred<void>();
    const second = deferred<void>();
    const send = vi
      .fn<(on: boolean) => Promise<void>>()
      .mockReturnValueOnce(first.promise)
      .mockReturnValueOnce(second.promise);
    const a = setEngagement("like", post, true, send);
    const b = setEngagement("like", post, false, send);
    const settled = Promise.allSettled([a, b]);
    first.resolve();
    await vi.waitFor(() => expect(send).toHaveBeenCalledTimes(2));
    second.reject(new Error("offline"));
    await settled;
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
  });
});

describe("one copy per item", () => {
  it("shows the same count to two consumers of one post", () => {
    const answer = deferred<void>();
    void setEngagement("like", post, true, () => answer.promise);
    const onFeed = withEngagement({ ...post });
    const onPostPage = withEngagement({ ...post, caption: "other copy" });
    expect(onFeed.like_count).toBe(4);
    expect(onPostPage.like_count).toBe(4);
    expect(onPostPage.liked).toBe(true);
    answer.resolve();
  });

  it("keeps a local tap over a fetch that lands while the send is out", () => {
    const answer = deferred<void>();
    void setEngagement("like", post, true, () => answer.promise);
    seedEngagement([{ id: "p1", liked: false, like_count: 3 }]);
    expect(engagementStore.get("p1")).toMatchObject({
      liked: true,
      like_count: 4,
    });
    answer.resolve();
  });

  it("takes the server values of a fetch once nothing is in flight", async () => {
    await setEngagement("like", post, true, async () => undefined);
    seedEngagement([{ id: "p1", liked: true, like_count: 10 }]);
    expect(engagementStore.get("p1")).toMatchObject({ like_count: 10 });
  });
});

describe("setFollow", () => {
  it("ticks the follower count at once and rolls back on failure", async () => {
    const answer = deferred<void>();
    const done = setFollow(
      "amara",
      { viewer_follows: false, followers_count: 10 },
      true,
      () => answer.promise,
      () => new Error("follow_failed"),
    );
    expect(followStore.get("amara")).toEqual({
      viewer_follows: true,
      followers_count: 11,
    });
    answer.reject(new Error("offline"));
    await expect(done).rejects.toThrow("follow_failed");
    expect(followStore.get("amara")).toEqual({
      viewer_follows: false,
      followers_count: 10,
    });
  });

  it("sends only the final state after follow, unfollow, follow", async () => {
    const first = deferred<void>();
    const send = vi.fn(() => first.promise);
    const row = { viewer_follows: false };
    const all = [
      setFollow("kemi", row, true, send),
      setFollow("kemi", row, false, send),
      setFollow("kemi", row, true, send),
    ];
    first.resolve();
    await Promise.all(all);
    expect(send).toHaveBeenCalledTimes(1);
    expect(followStore.get("kemi")?.viewer_follows).toBe(true);
  });
});
