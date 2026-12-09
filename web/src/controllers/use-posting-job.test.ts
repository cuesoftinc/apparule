import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";

const askForReview = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { askForReview: (...a: unknown[]) => askForReview(...a) },
  GATE_REFUSALS: ["refused_not_fashion", "refused_unsure", "refused_unsafe"],
}));

import { ApiError } from "@/lib/api";
import { usePostingJob } from "./use-posting-job";

const undo = vi.fn(async () => undefined);
beforeEach(() => {
  askForReview.mockReset();
  undo.mockClear();
});

describe("usePostingJob", () => {
  it("follows upload, check and done, and tells the owner of the job", async () => {
    const onDone = vi.fn();
    const { result } = renderHook(() => usePostingJob({ onDone }));
    let release: () => void = () => undefined;
    await act(async () => {
      void result.current.start("story", async ({ progress, checking }) => {
        progress(0.4);
        checking();
        await new Promise<void>((resolve) => (release = resolve));
        return { undo };
      });
    });
    expect(result.current.job?.phase).toBe("checking");
    await act(async () => release());
    expect(result.current.job?.phase).toBe("done");
    expect(onDone).toHaveBeenCalledWith("story");
  });

  it("says the safety check is starting while the file waits for it", async () => {
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    await act(async () => {
      void result.current.start("story", async ({ progress, starting }) => {
        progress(1);
        starting();
        return new Promise(() => undefined);
      });
    });
    expect(result.current.job?.phase).toBe("starting");
  });

  it("reports upload progress as a fraction", async () => {
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    await act(async () => {
      void result.current.start("reel", async ({ progress }) => {
        progress(0.42);
        return new Promise(() => undefined);
      });
    });
    expect(result.current.job).toMatchObject({
      phase: "uploading",
      fraction: 0.42,
    });
  });

  it.each([
    [
      new ApiError("refused_unsure", "Not sure", 422, { appeal_token: "t" }),
      "refused",
    ],
    [new ApiError("forbidden", "closed", 403), "gone"],
    [new ApiError("rate_limited", "limit", 429), "gone"],
    [new ApiError("server", "boom", 500), "failed"],
    [new Error("offline"), "failed"],
  ])("a %s ends as %s", async (error, phase) => {
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    await act(async () => {
      await result.current.start("story", async () => {
        throw error;
      });
    });
    expect(result.current.job?.phase).toBe(phase);
  });

  it("a 429 is a limit and a designer_required 403 says so", async () => {
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    await act(async () => {
      await result.current.start("story", async () => {
        throw new ApiError("rate_limited", "limit", 429);
      });
    });
    expect(result.current.job?.limitHit).toBe(true);
    await act(async () => {
      await result.current.start("reel", async () => {
        throw new ApiError("forbidden", "x", 403, {
          reason: "designer_required",
        });
      });
    });
    expect(result.current.job?.designerRequired).toBe(true);
  });

  it("Try Again runs the same job again", async () => {
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    const runner = vi
      .fn()
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValue({ undo });
    await act(async () => {
      await result.current.start("story", runner);
    });
    expect(result.current.job?.phase).toBe("failed");
    await act(async () => result.current.retry());
    expect(runner).toHaveBeenCalledTimes(2);
    expect(result.current.job?.phase).toBe("done");
  });

  it("a cancelled job that still lands is undone and does not finish", async () => {
    const onDone = vi.fn();
    const { result } = renderHook(() => usePostingJob({ onDone }));
    let release: () => void = () => undefined;
    await act(async () => {
      void result.current.start(
        "story",
        () =>
          new Promise((resolve) => {
            release = () => resolve({ undo });
          }),
      );
    });
    act(() => result.current.cancel());
    expect(result.current.job).toBeNull();
    await act(async () => release());
    expect(undo).toHaveBeenCalled();
    expect(onDone).not.toHaveBeenCalled();
  });

  it("asks for a review with the token of the refusal", async () => {
    askForReview.mockResolvedValue({});
    const { result } = renderHook(() => usePostingJob({ onDone: vi.fn() }));
    await act(async () => {
      await result.current.start("story", async () => {
        throw new ApiError("refused_unsure", "x", 422, { appeal_token: "tok" });
      });
    });
    await act(async () => result.current.askForReview());
    expect(askForReview).toHaveBeenCalledWith("tok");
    expect(result.current.job?.review).toBe("sent");
  });
});
