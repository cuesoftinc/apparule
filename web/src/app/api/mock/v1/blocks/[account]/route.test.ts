// POST /blocks/{account} in the mock: the block stands for people the Reels,
// live and messages stores seed, names its source for staff, and a blocked pair's Reel
// comments leave the list, as the API answers.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { inbox } from "@/mocks/messages-store";
import { getReelsStore, resetReelsStore } from "@/mocks/reels-store";
import { getStore, resetStore } from "@/mocks/store";
import { GET as getComments } from "../../posts/[id]/comments/route";
import { DELETE, POST } from "./route";

const at = (account: string) => ({ params: Promise.resolve({ account }) });

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
  resetReelsStore();
});

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("POST /api/mock/v1/blocks/{account}", () => {
  it("blocks a Reel's commenter, drops their comments, names the Reel, and an unblock brings them back", async () => {
    const reel = getReelsStore()
      .list("reels", null, 50)
      .items.find((r) =>
        getReelsStore()
          .commentsFor(r.id)
          .some((c) => c.author.username !== "kiki.adeyemi"),
      )!;
    const author = getReelsStore()
      .commentsFor(reel.id)
      .find((c) => c.author.username !== "kiki.adeyemi")!.author.username;
    const read = async () =>
      (
        (await (
          await getComments(
            new Request(`http://test/api/mock/v1/posts/${reel.id}/comments`),
            { params: Promise.resolve({ id: reel.id }) },
          )
        ).json()) as { items: { author: { username: string } }[] }
      ).items.map((c) => c.author.username);
    expect(await read()).toContain(author);

    const res = await POST(
      new Request(`http://test/api/mock/v1/blocks/${author}`, {
        method: "POST",
        body: JSON.stringify({ from_kind: "comment", from_id: "c-1" }),
      }),
      at(author),
    );
    expect(res.status).toBe(204);
    expect(await read()).not.toContain(author);
    const row = getStore()
      .moderationQueue("kiki.adeyemi")
      .find((r) => r.reason === "blocked");
    expect(row?.detail).toBe("Blocked from comment c-1");

    await DELETE(
      new Request(`http://test/api/mock/v1/blocks/${author}`, {
        method: "DELETE",
      }),
      at(author),
    );
    expect(await read()).toContain(author);
  });

  it("blocks a chat member the messages store seeds: their direct chat leaves the inbox and returns on unblock", async () => {
    const chats = () =>
      inbox(getStore(), "kiki.adeyemi", "primary").map((c) => c.id);
    expect(chats()).toContain("conv-nneka");
    const res = await POST(
      new Request("http://test/api/mock/v1/blocks/nnekaobi", {
        method: "POST",
        body: JSON.stringify({
          from_kind: "conversation",
          from_id: "conv-nneka",
        }),
      }),
      at("nnekaobi"),
    );
    expect(res.status).toBe(204);
    expect(chats()).not.toContain("conv-nneka");
    await DELETE(
      new Request("http://test/api/mock/v1/blocks/nnekaobi", {
        method: "DELETE",
      }),
      at("nnekaobi"),
    );
    expect(chats()).toContain("conv-nneka");
  });
});
