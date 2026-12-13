// Discord invite: the member count is the one number the Community card may
// show, and every failure path resolves to null (neutral card).
import { afterEach, describe, expect, it, vi } from "vitest";
import { discordRepo, inviteCodeOf } from "./discord-repo";

const INVITE = "https://discord.gg/CDfZxxrxbb";

afterEach(() => {
  vi.unstubAllGlobals();
});

function answer(body: unknown, status = 200) {
  const fetchMock = vi
    .fn()
    .mockResolvedValue(new Response(JSON.stringify(body), { status }));
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}

describe("inviteCodeOf", () => {
  it("takes the code at the end of the link", () => {
    expect(inviteCodeOf(INVITE)).toBe("CDfZxxrxbb");
    expect(inviteCodeOf(`${INVITE}/`)).toBe("CDfZxxrxbb");
  });
});

describe("discordRepo.memberCount", () => {
  it("returns approximate_member_count, asking for it once an hour", async () => {
    const fetchMock = answer({ approximate_member_count: 164 });
    await expect(discordRepo.memberCount(INVITE)).resolves.toBe(164);
    const [url, init] = fetchMock.mock.calls[0] as [
      string,
      RequestInit & { next?: { revalidate?: number } },
    ];
    expect(url).toBe(
      "https://discord.com/api/v10/invites/CDfZxxrxbb?with_counts=true",
    );
    expect(init.next?.revalidate).toBe(3600);
    expect(init.headers).not.toHaveProperty("Authorization");
  });

  it("returns null on a non-OK response", async () => {
    answer({ message: "Unknown Invite" }, 404);
    await expect(discordRepo.memberCount(INVITE)).resolves.toBeNull();
  });

  it("returns null when the payload has no usable count", async () => {
    for (const body of [
      {},
      { approximate_member_count: "164" },
      { approximate_member_count: 0 },
      { approximate_member_count: -3 },
      { approximate_member_count: 12.5 },
    ]) {
      answer(body);
      await expect(discordRepo.memberCount(INVITE)).resolves.toBeNull();
    }
  });

  it("returns null on network failure and on a timeout", async () => {
    vi.stubGlobal("fetch", vi.fn().mockRejectedValue(new Error("offline")));
    await expect(discordRepo.memberCount(INVITE)).resolves.toBeNull();
    vi.stubGlobal(
      "fetch",
      vi.fn().mockRejectedValue(new DOMException("timed out", "TimeoutError")),
    );
    await expect(discordRepo.memberCount(INVITE)).resolves.toBeNull();
  });

  it("never calls Discord for a link without a usable code", async () => {
    const fetchMock = answer({ approximate_member_count: 164 });
    await expect(
      discordRepo.memberCount("https://discord.gg/"),
    ).resolves.toBeNull();
    await expect(
      discordRepo.memberCount("https://discord.gg/a?b=c"),
    ).resolves.toBeNull();
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
