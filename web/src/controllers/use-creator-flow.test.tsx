import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));

let account: {
  username: string;
  designer: { enabled: boolean };
  age_band?: string;
} | null;
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ account }) }));

const camera = { status: "ready" };
vi.mock("./use-creator-camera", () => ({ useCamera: () => camera }));
vi.mock("./use-own-looks", () => ({
  useOwnLooks: () => ({
    state: { status: "ready", looks: [] },
    reload: vi.fn(),
  }),
}));
vi.mock("@/lib/clip", () => ({
  clipFrames: vi.fn().mockResolvedValue(["f1", "f2"]),
}));

const uploadMedia = vi.fn();
const storyCreate = vi.fn();
const storyRemove = vi.fn();
const reelCreate = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    remove: vi.fn(),
    askForReview: vi.fn(),
  },
  GATE_REFUSALS: ["refused_unsure"],
}));
vi.mock("@/models/repositories/stories-repo", () => ({
  storiesRepo: {
    create: (...a: unknown[]) => storyCreate(...a),
    remove: (...a: unknown[]) => storyRemove(...a),
  },
}));
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: { create: (...a: unknown[]) => reelCreate(...a) },
}));

import { onPosted } from "./creator-events";
import type { CapturedMedia } from "./use-creator-camera";
import { useCreatorFlow } from "./use-creator-flow";

const showToast = vi.fn();
const media = (kind: "photo" | "video", durationMs = 0): CapturedMedia => ({
  file: new File(["x"], kind === "photo" ? "a.jpg" : "a.webm"),
  previewUrl: "blob:p",
  kind,
  durationMs,
  posterUrl: "blob:poster",
});

beforeEach(() => {
  account = {
    username: "amara",
    designer: { enabled: true },
    age_band: "18_plus",
  };
  push.mockReset();
  showToast.mockReset();
  uploadMedia.mockReset().mockResolvedValue({ id: "m1", url: "/u" });
  storyCreate.mockReset().mockResolvedValue({ id: "s1" });
  storyRemove.mockReset();
  reelCreate.mockReset().mockResolvedValue({ id: "r1" });
});

const flow = () => renderHook(() => useCreatorFlow({ showToast }));

describe("useCreatorFlow", () => {
  it("opens at capture for the kind asked and closes to nothing", () => {
    const { result } = flow();
    expect(result.current.position).toBeNull();
    act(() => result.current.open("story"));
    expect(result.current.position).toEqual({
      kind: "story",
      stage: "capture",
    });
    act(() => result.current.close());
    expect(result.current.position).toBeNull();
  });

  it("everyone may post to everyone only as an adult designer", () => {
    expect(flow().result.current.canEveryone).toBe(true);
    account = { username: "k", designer: { enabled: true }, age_band: "13_17" };
    expect(flow().result.current.canEveryone).toBe(false);
    account = {
      username: "k",
      designer: { enabled: false },
      age_band: "18_plus",
    };
    expect(flow().result.current.canEveryone).toBe(false);
  });

  it("a story photo goes to edit; a story clip over 15 s is refused", () => {
    const { result } = flow();
    act(() => result.current.open("story"));
    act(() => result.current.accept(media("video", 16_000)));
    expect(result.current.limitNote).toBe(
      "Story clips can be up to 15 seconds",
    );
    expect(result.current.stage).toBe("capture");
    act(() => result.current.accept(media("photo")));
    expect(result.current.stage).toBe("edit");
  });

  it("a Reel must be a video of at least 3 s, and goes to details trimmed to 90 s", async () => {
    const { result } = flow();
    act(() => result.current.open("reel"));
    act(() => result.current.accept(media("photo")));
    expect(result.current.limitNote).toMatch(/Reels are videos/);
    act(() => result.current.accept(media("video", 2_000)));
    expect(result.current.limitNote).toBe("Hold for at least 3 seconds");
    act(() => result.current.accept(media("video", 120_000)));
    expect(result.current.stage).toBe("details");
    expect(result.current.trim).toEqual({ startMs: 0, endMs: 90_000 });
    await waitFor(() => expect(result.current.frames).toEqual(["f1", "f2"]));
  });

  it("posts a story with its text and audience, then announces it", async () => {
    const heard = vi.fn();
    const off = onPosted(heard);
    const { result } = flow();
    act(() => result.current.open("story"));
    act(() => result.current.accept(media("photo")));
    act(() => {
      result.current.setText("  New drop  ");
      result.current.setAudience("everyone");
    });
    await act(async () => result.current.startPost());
    await waitFor(() => expect(heard).toHaveBeenCalledWith("story"));
    off();
    expect(uploadMedia.mock.calls[0]![1]).toMatchObject({ kind: "story" });
    expect(storyCreate).toHaveBeenCalledWith({
      media_id: "m1",
      audience: "everyone",
      text_overlay: "New drop",
      look_post_id: undefined,
    });
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Your story is live",
    });
    expect(result.current.position).toBeNull();
  });

  it("posts a Reel with the kept length and the caption", async () => {
    const { result } = flow();
    act(() => result.current.open("reel"));
    act(() => result.current.accept(media("video", 30_000)));
    act(() => {
      result.current.setTrim({ startMs: 5_000, endMs: 25_000 });
      result.current.setCaption("Runway");
    });
    await act(async () => result.current.startPost());
    await waitFor(() => expect(reelCreate).toHaveBeenCalled());
    expect(uploadMedia.mock.calls[0]![1]).toMatchObject({
      kind: "reel",
      durationMs: 20_000,
    });
    expect(reelCreate).toHaveBeenCalledWith(
      expect.objectContaining({
        media_id: "m1",
        caption: "Runway",
        duration_ms: 20_000,
      }),
    );
  });

  it("a failed posting dismissed returns to the form with the failed flag", async () => {
    uploadMedia.mockRejectedValue(new Error("offline"));
    const { result } = flow();
    act(() => result.current.open("reel"));
    act(() => result.current.accept(media("video", 10_000)));
    await act(async () => result.current.startPost());
    await waitFor(() => expect(result.current.job?.phase).toBe("failed"));
    act(() => result.current.dismissFailed());
    expect(result.current.stage).toBe("details");
    expect(result.current.checkFailed).toBe(true);
    expect(result.current.job).toBeNull();
  });

  it("cancelling a posting goes back to edit for a story", async () => {
    uploadMedia.mockReturnValue(new Promise(() => undefined));
    const { result } = flow();
    act(() => result.current.open("story"));
    act(() => result.current.accept(media("photo")));
    await act(async () => result.current.startPost());
    expect(result.current.stage).toBe("posting");
    act(() => result.current.cancelPosting());
    expect(result.current.stage).toBe("edit");
  });

  it("Home closes the creator and goes to the feed", () => {
    const { result } = flow();
    act(() => result.current.open("story"));
    act(() => result.current.goHome());
    expect(result.current.position).toBeNull();
    expect(push).toHaveBeenCalledWith("/dashboard");
  });
});
