import { afterEach, describe, expect, it, vi } from "vitest";
import { storiesRepo } from "./stories-repo";

afterEach(() => vi.unstubAllGlobals());

const reply = (status: number, body: unknown) =>
  vi.fn().mockResolvedValue(
    new Response(JSON.stringify(body), {
      status,
      headers: { "Content-Type": "application/json" },
    }),
  );

describe("an account's stories", () => {
  it("reads a 404 as an empty list", async () => {
    vi.stubGlobal("fetch", reply(404, { error: { code: "not_found" } }));
    expect(await storiesRepo.forAccount("kemi.asoebi")).toEqual({
      items: [],
      next_cursor: null,
    });
  });

  it("still throws on a server error", async () => {
    vi.stubGlobal("fetch", reply(403, { error: { code: "forbidden" } }));
    await expect(storiesRepo.forAccount("kemi.asoebi")).rejects.toMatchObject({
      status: 403,
    });
  });
});
