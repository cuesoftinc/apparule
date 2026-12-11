import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";
import { ApiError } from "@/lib/api";

const get = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { get: (...a: unknown[]) => get(...a) },
}));
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {},
}));

import { usePost } from "./use-post";

beforeEach(() => {
  get.mockReset();
});

describe("a post that cannot be read", () => {
  it("is not found when the API answers 404", async () => {
    get.mockRejectedValueOnce(new ApiError("not_found", "Not found", 404));
    const { result } = renderHook(() => usePost("p1"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.notFound).toBe(true);
    expect(result.current.post).toBeNull();
    expect(result.current.error).toBe("Not found");
  });

  it("is a plain failure for any other error", async () => {
    get.mockRejectedValueOnce(new ApiError("internal", "Boom", 500));
    const { result } = renderHook(() => usePost("p1"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.notFound).toBe(false);
    expect(result.current.error).toBe("Boom");
  });

  it("clears not found when a retry finds the post", async () => {
    get.mockRejectedValueOnce(new ApiError("not_found", "Not found", 404));
    const { result } = renderHook(() => usePost("p1"));
    await waitFor(() => expect(result.current.notFound).toBe(true));
    get.mockResolvedValue({
      id: "p1",
      caption: "",
      media: [],
    } as unknown as Post);
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.post?.id).toBe("p1"));
    expect(result.current.notFound).toBe(false);
    expect(result.current.error).toBeNull();
  });
});
