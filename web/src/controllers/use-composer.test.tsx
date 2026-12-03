// Composer controller — B5 media limits, background uploads, publish gating
// with the "Outfit by {designer}" alt-text default.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const uploadMedia = vi.fn();
const create = vi.fn();
const askForReview = vi.fn();
const push = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    create: (...a: unknown[]) => create(...a),
    askForReview: (...a: unknown[]) => askForReview(...a),
  },
  GATE_REFUSALS: ["refused_not_fashion", "refused_unsure", "refused_unsafe"],
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push }),
}));

import { ApiError } from "@/lib/api";
import { useComposer } from "./use-composer";

function imageFile(name: string, type = "image/jpeg", size = 1024): File {
  const file = new File([new ArrayBuffer(size)], name, { type });
  return file;
}

beforeEach(() => {
  uploadMedia.mockReset();
  create.mockReset();
  askForReview.mockReset();
  push.mockReset();
  URL.createObjectURL ??= () => "blob:mock";
  vi.stubGlobal(
    "URL",
    Object.assign(URL, { createObjectURL: () => "blob:mock" }),
  );
});

describe("useComposer", () => {
  it("rejects wrong types and caps at 10 images", async () => {
    uploadMedia.mockResolvedValue({ id: "med", url: "/api/mock/v1/media/med" });
    const { result } = renderHook(() => useComposer());
    act(() => result.current.addFiles([imageFile("a.gif", "image/gif")]));
    expect(result.current.media).toHaveLength(0);
    expect(result.current.dropError).toMatch(/JPEG, PNG, or WebP/);

    act(() =>
      result.current.addFiles(
        Array.from({ length: 11 }, (_, i) => imageFile(`f${i}.jpg`)),
      ),
    );
    expect(result.current.media).toHaveLength(10);
    expect(result.current.dropError).toMatch(/at most 10/);
  });

  it("publishes with uploaded urls and default alt text", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/api/mock/v1/media/m1" });
    create.mockResolvedValue({ id: "post-new" });
    const { result } = renderHook(() => useComposer());
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    await waitFor(() => expect(result.current.uploading).toBe(false));
    act(() =>
      result.current.setDetails({
        ...result.current.details,
        caption: "First drop",
      }),
    );
    expect(result.current.canPublish).toBe(true);
    await act(() => result.current.publish("Kiki Studio"));
    expect(create).toHaveBeenCalledWith(
      expect.objectContaining({
        caption: "First drop",
        media: [
          expect.objectContaining({
            url: "/api/mock/v1/media/m1",
            alt_text: "Outfit by Kiki Studio",
          }),
        ],
      }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard");
  });

  it("blocks publish while uploads are pending or caption empty", async () => {
    let resolveUpload: (v: { id: string; url: string }) => void;
    uploadMedia.mockReturnValue(
      new Promise((resolve) => {
        resolveUpload = resolve;
      }),
    );
    const { result } = renderHook(() => useComposer());
    act(() => result.current.addFiles([imageFile("slow.jpg")]));
    act(() =>
      result.current.setDetails({
        ...result.current.details,
        caption: "Caption",
      }),
    );
    expect(result.current.uploading).toBe(true);
    expect(result.current.canPublish).toBe(false);
    await act(async () => {
      resolveUpload!({ id: "m", url: "/u" });
      await Promise.resolve();
    });
    await waitFor(() => expect(result.current.canPublish).toBe(true));
  });

  describe("upload gate refusals", () => {
    const refuse = (code: string, details?: Record<string, unknown>) =>
      uploadMedia.mockRejectedValue(
        new ApiError(code, `Plain words for ${code}`, 422, details),
      );

    it("shows the reason and offers no review for a clear refusal", async () => {
      refuse("refused_not_fashion", { outcome: "refused_not_fashion" });
      const { result } = renderHook(() => useComposer());
      act(() => result.current.addFiles([imageFile("cat.jpg")]));
      await waitFor(() => expect(result.current.media[0].error).toBeTruthy());
      const [tile] = result.current.media;
      expect(tile.refusal).toEqual({
        message: "Plain words for refused_not_fashion",
        appealToken: null,
        review: "idle",
      });
      await act(() => result.current.askForReview(tile.localId));
      expect(askForReview).not.toHaveBeenCalled();
      expect(result.current.canPublish).toBe(false);
    });

    it("asks for a review of an unsure photo with its token", async () => {
      refuse("refused_unsure", { appeal_token: "tok-1" });
      askForReview.mockResolvedValue({ status: "in_review" });
      const { result } = renderHook(() => useComposer());
      act(() => result.current.addFiles([imageFile("blur.jpg")]));
      await waitFor(() =>
        expect(result.current.media[0].refusal?.appealToken).toBe("tok-1"),
      );
      await act(() =>
        result.current.askForReview(result.current.media[0].localId),
      );
      expect(askForReview).toHaveBeenCalledWith("tok-1");
      expect(result.current.media[0].refusal?.review).toBe("sent");
    });

    it("lets the person try again when the request fails", async () => {
      refuse("refused_unsure", { appeal_token: "tok-2" });
      askForReview.mockRejectedValue(new Error("offline"));
      const { result } = renderHook(() => useComposer());
      act(() => result.current.addFiles([imageFile("blur.jpg")]));
      await waitFor(() => expect(result.current.media[0].refusal).toBeTruthy());
      await act(() =>
        result.current.askForReview(result.current.media[0].localId),
      );
      expect(result.current.media[0].refusal?.review).toBe("failed");
    });

    it("keeps the generic message for any other failure", async () => {
      uploadMedia.mockRejectedValue(new ApiError("upload_failed", "x", 503));
      const { result } = renderHook(() => useComposer());
      act(() => result.current.addFiles([imageFile("look.jpg")]));
      await waitFor(() =>
        expect(result.current.media[0].error).toBe("Upload failed"),
      );
      expect(result.current.media[0].refusal).toBeNull();
    });
  });
});
