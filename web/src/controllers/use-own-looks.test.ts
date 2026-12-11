import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const posts = vi.fn();
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: { posts: (...a: unknown[]) => posts(...a) },
}));

import { useOwnLooks } from "./use-own-looks";

const post = (id: string, price: number | null) => ({
  id,
  caption: `Look ${id}\nmore`,
  base_price_cents: price,
  currency: "NGN",
  media: [{ url: `/m/${id}` }],
});

beforeEach(() => {
  posts.mockReset();
});

describe("useOwnLooks", () => {
  it("keeps only priced posts", async () => {
    posts.mockResolvedValue({ items: [post("a", 5000), post("b", null)] });
    const { result } = renderHook(() => useOwnLooks("amara", true));
    expect(result.current.state.status).toBe("loading");
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    const state = result.current.state;
    if (state.status !== "ready") throw new Error("not ready");
    expect(state.looks.map((l) => l.postId)).toEqual(["a"]);
    expect(state.looks[0]).toMatchObject({
      priceMinor: 5000,
      currency: "NGN",
      thumbUrl: "/m/a",
    });
  });

  it("an error can be reloaded", async () => {
    posts.mockRejectedValueOnce(new Error("offline"));
    const { result } = renderHook(() => useOwnLooks("amara", true));
    await waitFor(() => expect(result.current.state.status).toBe("error"));
    posts.mockResolvedValue({ items: [] });
    act(() => result.current.reload());
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
  });

  it("does nothing while disabled", () => {
    renderHook(() => useOwnLooks("amara", false));
    expect(posts).not.toHaveBeenCalled();
  });
});
